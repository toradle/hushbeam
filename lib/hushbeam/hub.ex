defmodule Hushbeam.Hub do
  @moduledoc """
  Single writer for a small personal hub. Persist first, notify second.
  An inbox event remains pending until its intended recipient acknowledges it.
  """
  use GenServer
  alias Hushbeam.Gateway
  @limit 1000

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, Keyword.take(opts, [:name]))
  def request(server, token, action), do: GenServer.call(server, {token, action}, 35_000)

  @impl true
  def init(opts) do
    file = Keyword.fetch!(opts, :file)

    state =
      case File.read(file) do
        {:ok, data} -> JSON.decode!(data)
        {:error, :enoent} -> %{"events" => [], "tasks" => %{}, "subscriptions" => %{}}
        {:error, reason} -> raise File.Error, reason: reason, action: "read", path: file
      end

    hub = %{file: file, cfg: Keyword.fetch!(opts, :config), state: state, waiting: %{}, seen: %{}}
    # Never replay an external POST after a crash.
    recovered =
      Enum.reduce(state["tasks"], state, fn
        {id, %{"tool" => _, "status" => "pending"}}, acc ->
          finish(acc, id, "failed", "Interrupted. Verify provider before retrying.")

        _, acc ->
          acc
      end)

    {:ok, commit(hub, recovered)}
  end

  @impl true
  def handle_call({token, action}, from, h) do
    who = h.cfg.tokens[token] || throw(:unauthorized)
    h = put_in(h.seen[who], System.monotonic_time(:second))

    case action do
      %{"op" => "listen"} ->
        case inbox(h, who) do
          [] ->
            ref = make_ref()
            Process.send_after(self(), {:timeout, ref}, 20_000)
            if map_size(h.waiting) >= 128, do: throw(:busy)
            {:noreply, put_in(h.waiting[ref], {who, from})}

          messages ->
            {:reply, {:ok, %{events: messages}}, h}
        end

      _ ->
        {response, state} = act(h, who, action)
        {:reply, {:ok, response}, commit(h, state)}
    end
  catch
    :throw, reason -> {:reply, {:error, reason}, h}
  end

  @impl true
  def handle_info({:timeout, ref}, h) do
    case Map.pop(h.waiting, ref) do
      {nil, _} ->
        {:noreply, h}

      {{_, from}, rest} ->
        GenServer.reply(from, {:ok, %{events: []}})
        {:noreply, %{h | waiting: rest}}
    end
  end

  def handle_info({:dispatch, id, tool, input}, h) do
    hub = self()

    Task.Supervisor.start_child(Hushbeam.Jobs, fn ->
      {status, text} = Gateway.run(tool, input)
      send(hub, {:result, id, status, text})
    end)

    {:noreply, h}
  end

  def handle_info({:result, id, status, text}, h),
    do: {:noreply, commit(h, finish(h.state, id, status, text))}

  defp commit(%{state: st} = h, st), do: h

  defp commit(h, state) do
    tmp = h.file <> ".tmp"
    File.write!(tmp, JSON.encode!(state), [:sync])
    File.rename!(tmp, h.file)
    h = %{h | state: state}

    remaining =
      Map.reject(h.waiting, fn {_, {who, from}} ->
        case inbox(h, who) do
          [] ->
            false

          messages ->
            GenServer.reply(from, {:ok, %{events: messages}})
            true
        end
      end)

    %{h | waiting: remaining}
  end

  defp allowed?(cfg, a, b) do
    x = cfg.agents[a]
    y = cfg.agents[b]

    cond do
      is_nil(x) or is_nil(y) -> false
      a == b or a == "owner" or b == "owner" -> true
      true -> x["silo"] == y["silo"] and Enum.any?(x["teams"], &(&1 in y["teams"]))
    end
  end

  defp visible?(h, who, e),
    do: who in [e["from"], e["to"]] and allowed?(h.cfg, e["from"], e["to"])

  defp inbox(h, who) do
    h.state["events"]
    |> Enum.filter(&(&1["to"] == who and &1["pending"] and visible?(h, who, &1)))
    |> Enum.reverse()
    |> Enum.take(20)
  end

  defp id, do: Base.url_encode64(:crypto.strong_rand_bytes(12), padding: false)

  defp field(map, k, n \\ 4096) do
    s = map[k]
    unless is_binary(s) and byte_size(s) <= n and String.trim(s) != "", do: throw(:invalid)
    s
  end

  defp peer(h, who, a) do
    to = field(a, "to", 48)
    unless to != who and allowed?(h.cfg, who, to), do: throw(:forbidden)
    to
  end

  defp publish(st, from, to, type, text, attrs \\ %{}) do
    event =
      Map.merge(
        %{
          "id" => id(),
          "at" => System.system_time(:millisecond),
          "from" => from,
          "to" => to,
          "type" => type,
          "text" => text,
          "pending" => true
        },
        attrs
      )

    # Never evict pending work to make room for history.
    {pending, history} = Enum.split_with(st["events"], & &1["pending"])

    if length(pending) >= @limit and type not in ["task.completed", "task.failed"],
      do: throw(:full)

    keep = MapSet.new(Enum.take(history, 199), & &1["id"])
    events = Enum.filter(st["events"], &(&1["pending"] or MapSet.member?(keep, &1["id"])))
    Map.put(st, "events", [event | events])
  end

  defp act(h, who, %{"op" => "status"} = a) do
    agents =
      for {name, _} <- h.cfg.agents, allowed?(h.cfg, who, name) do
        %{
          id: name,
          recent:
            Map.has_key?(h.seen, name) and System.monotonic_time(:second) - h.seen[name] < 45
        }
      end

    tools = for {name, t} <- h.cfg.tools, Gateway.permitted?(t, who), do: name

    events =
      if a["history"] == true do
        h.state["events"] |> Enum.filter(&visible?(h, who, &1)) |> Enum.reverse()
      else
        []
      end

    {%{
       id: who,
       agents: agents,
       tools: tools,
       subscriptions: h.state["subscriptions"][who] || [],
       events: events
     }, h.state}
  end

  defp act(h, who, %{"op" => "inbox"}), do: {%{events: inbox(h, who)}, h.state}

  defp act(h, who, %{"op" => "ack", "ids" => ids}) when is_list(ids) and length(ids) <= 100 do
    events =
      Enum.map(h.state["events"], fn e ->
        if e["to"] == who and e["id"] in ids, do: Map.put(e, "pending", false), else: e
      end)

    {%{ok: true}, Map.put(h.state, "events", events)}
  end

  defp act(h, who, %{"op" => "send"} = a) do
    to = peer(h, who, a)
    {%{sent: to}, publish(h.state, who, to, "message", field(a, "text"))}
  end

  defp act(h, who, %{"op" => op} = a) when op in ["subscribe", "unsubscribe", "emit"] do
    topic = field(a, "topic", 80)
    unless Regex.match?(~r/^[a-z0-9_.-]+$/, topic), do: throw(:invalid)

    if op == "emit" do
      text = field(a, "text")

      targets =
        for {name, topics} <- h.state["subscriptions"],
            name != who,
            topic in topics,
            allowed?(h.cfg, who, name),
            do: name

      st =
        Enum.reduce(targets, h.state, &publish(&2, who, &1, "event", text, %{"topic" => topic}))

      {%{delivered: length(targets)}, st}
    else
      old = h.state["subscriptions"][who] || []
      topics = if op == "subscribe", do: Enum.uniq([topic | old]), else: List.delete(old, topic)
      if length(topics) > 64, do: throw(:full)
      {%{subscriptions: topics}, put_in(h.state, ["subscriptions", who], topics)}
    end
  end

  defp act(h, who, %{"op" => op} = a) when op in ["delegate", "invoke"] do
    id = id()
    tasks = h.state["tasks"]

    if map_size(tasks) >= 500 or Enum.count(h.state["events"], & &1["pending"]) >= @limit,
      do: throw(:full)

    base = %{"from" => who, "status" => "pending"}

    {task, st} =
      if op == "delegate" do
        to = peer(h, who, a)

        {Map.put(base, "to", to),
         publish(h.state, who, to, "task.assigned", field(a, "text"), %{"task" => id})}
      else
        if Enum.count(tasks, fn {_, task} -> Map.has_key?(task, "tool") end) >= 8,
          do: throw(:busy)

        name = field(a, "tool", 80)
        tool = h.cfg.tools[name]
        unless Gateway.permitted?(tool, who), do: throw(:forbidden)
        unless is_map(a["input"]), do: throw(:invalid)
        send(self(), {:dispatch, id, tool, a["input"]})
        {Map.merge(base, %{"to" => who, "tool" => name}), h.state}
      end

    {%{task: id, status: "pending"}, put_in(st, ["tasks", id], task)}
  end

  defp act(h, who, %{"op" => "finish", "status" => s} = a) when s in ["completed", "failed"] do
    id = field(a, "task", 32)
    task = h.state["tasks"][id]

    unless task && task["to"] == who && !task["tool"] && allowed?(h.cfg, who, task["from"]),
      do: throw(:forbidden)

    {%{ok: true}, finish(h.state, id, s, field(a, "text"))}
  end

  defp act(_, _, _), do: throw(:invalid)

  defp finish(st, id, status, text) do
    {task, st} = pop_in(st, ["tasks", id])

    st =
      Map.update!(st, "events", fn events ->
        Enum.map(events, fn e ->
          if e["task"] == id and e["type"] == "task.assigned",
            do: Map.put(e, "pending", false),
            else: e
        end)
      end)

    attrs = Map.put(Map.take(task, ["tool"]), "task", id)
    publish(st, task["to"], task["from"], "task." <> status, text, attrs)
  end
end
