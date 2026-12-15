defmodule Hushbeam.HubTest do
  use ExUnit.Case, async: true
  alias Hushbeam.Hub
  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    agents =
      for {who, teams, silo} <- [
            {"a", ["studio"], "one"},
            {"b", ["studio"], "one"},
            {"private", [], "one"},
            {"other", ["studio"], "two"},
            {"owner", [], "admin"}
          ],
          into: %{},
          do: {who, %{"teams" => teams, "silo" => silo}}

    cfg = %{agents: agents, tokens: Map.new(Map.keys(agents), &{&1, &1}), tools: %{}}
    opts = [config: cfg, file: Path.join(dir, "db")]
    %{hub: start_supervised!({Hub, opts}), opts: opts}
  end

  defp call(h, who, op, args \\ %{}), do: Hub.request(h, who, Map.put(args, "op", op))

  test "private and other silo agents cannot be reached, discovered or spoofed", %{hub: h} do
    assert {:error, :unauthorized} = call(h, "bogus", "status")
    {:ok, %{agents: agents}} = call(h, "a", "status")
    assert Enum.sort(Enum.map(agents, & &1.id)) == ~w(a b owner)

    for to <- ~w(private other bogus) do
      assert {:error, :forbidden} = call(h, "a", "send", %{"to" => to, "text" => "no"})
    end

    call(h, "owner", "send", %{"to" => "private", "text" => "hello", "from" => "a"})
    assert {:ok, %{events: [%{"from" => "owner"}]}} = call(h, "private", "inbox")
  end

  test "completion wakes only the delegator and only the assignee may finish", %{hub: h} do
    {:ok, %{task: id}} = call(h, "a", "delegate", %{"to" => "b", "text" => "build"})

    assert {:ok, %{events: [%{"task" => ^id, "type" => "task.assigned"}]}} =
             call(h, "b", "listen")

    wait = Task.async(fn -> call(h, "a", "listen") end)
    assert nil == Task.yield(wait, 25)
    result = %{"task" => id, "status" => "completed", "text" => "ready"}
    assert {:error, :forbidden} = call(h, "other", "finish", result)
    assert {:ok, _} = call(h, "b", "finish", result)
    assert {:error, :forbidden} = call(h, "b", "finish", result)
    assert {:ok, %{events: []}} = call(h, "b", "inbox")
    assert {:ok, %{events: [%{"type" => "task.completed", "task" => ^id}]}} = Task.await(wait)
    assert {:ok, %{events: []}} = call(h, "other", "inbox")
  end

  test "subscriptions and unacknowledged events survive restart, isolated by silo", %{
    hub: h,
    opts: opts
  } do
    for who <- ~w(a other), do: call(h, who, "subscribe", %{"topic" => "build"})
    assert {:ok, %{delivered: 1}} = call(h, "b", "emit", %{"topic" => "build", "text" => "ok"})
    stop_supervised!(Hub)
    h = start_supervised!({Hub, opts})
    assert {:ok, %{events: [%{"id" => id}]}} = call(h, "a", "inbox")
    call(h, "b", "ack", %{"ids" => [id]})
    assert {:ok, %{events: [_]}} = call(h, "a", "inbox")
    call(h, "a", "ack", %{"ids" => [id]})
    assert {:ok, %{events: []}} = call(h, "a", "inbox")
    assert {:ok, %{subscriptions: ["build"]}} = call(h, "a", "status")
    assert {:ok, %{events: []}} = call(h, "other", "inbox")
  end

  test "invalid requests and tool grants", %{hub: h} do
    assert {:error, :invalid} = call(h, "a", "send", %{"to" => "b", "text" => []})
    assert {:error, :forbidden} = call(h, "a", "invoke", %{"tool" => "secret", "input" => %{}})
    assert {:error, :invalid} = call(h, "a", "subscribe", %{"topic" => "*"})
    assert {:ok, _} = call(h, "a", "status")
  end

  test "offline gateway failure is delivered only to the caller", %{opts: opts} do
    start_supervised!({Task.Supervisor, name: Hushbeam.Jobs})

    cfg = %{
      opts[:config]
      | tools: %{
          "test" => %{
            "allow" => ["a"],
            "url" => "https://example.invalid",
            "secret_env" => "HUSHBEAM_TEST_ABSENT_CREDENTIAL"
          }
        }
    }

    stop_supervised!(Hub)
    h = start_supervised!({Hub, Keyword.put(opts, :config, cfg)})
    assert {:ok, %{task: id}} = call(h, "a", "invoke", %{"tool" => "test", "input" => %{}})
    assert {:ok, %{events: [%{"task" => ^id, "type" => "task.failed"}]}} = call(h, "a", "listen")
    assert {:ok, %{events: []}} = call(h, "b", "inbox")
  end

  test "MCP and HTTP enforce the same identity", %{hub: h} do
    rpc = %{
      "jsonrpc" => "2.0",
      "id" => 1,
      "method" => "tools/call",
      "params" => %{
        "name" => "hushbeam",
        "arguments" => %{"op" => "send", "to" => "b", "text" => "ok"}
      }
    }

    for {k, code} <- [{"bad", 401}, {"a", 200}] do
      res =
        Plug.Test.conn(:post, "/mcp", JSON.encode!(rpc))
        |> Plug.Conn.put_req_header("authorization", "Bearer " <> k)
        |> Hushbeam.Router.call(hub: h)

      assert res.status == code
    end

    assert {:ok, %{events: [%{"from" => "a"}]}} = call(h, "b", "inbox")
  end
end
