defmodule Hushbeam.Local do
  @moduledoc """
  Local-only lifecycle commands for the release wrapper. The working directory
  is the private data directory. Relative paths fit macOS socket name limits.
  """
  use GenServer
  @path "control.sock"
  @addr {:local, @path}
  @opts [:binary, active: false, packet: 4, packet_size: 65_536]

  def start_link(address), do: GenServer.start_link(__MODULE__, address)

  @impl true
  def init({ip, port}) do
    case connect() do
      {:error, :econnrefused} -> File.rm!(@path)
      {:error, :enoent} -> :ok
      _ -> raise "Data directory already in use"
    end

    {:ok, socket} = :gen_tcp.listen(0, [{:ip, @addr} | @opts])
    host = ip |> :inet.ntoa() |> to_string()
    host = if tuple_size(ip) == 8, do: "[#{host}]", else: host
    url = "http://#{host}:#{port}"
    spawn_link(fn -> accept(socket, url) end)
    {:ok, socket}
  end

  defp connect, do: :gen_tcp.connect(@addr, 0, @opts, 1000)

  defp accept(socket, url) do
    {:ok, client} = :gen_tcp.accept(socket)

    case :gen_tcp.recv(client, 0, 2000) do
      {:ok, "stop"} ->
        :gen_tcp.send(client, "Stopping Hushbeam")
        :init.stop()

      {:ok, "url"} ->
        :gen_tcp.send(client, url)

      {:ok, "status"} ->
        :gen_tcp.send(client, "Hushbeam running at " <> url)

      _ ->
        :ok
    end

    :gen_tcp.close(client)
    accept(socket, url)
  end

  def run(action) do
    case connect() do
      {:ok, client} ->
        :ok = :gen_tcp.send(client, action)
        {:ok, reply} = :gen_tcp.recv(client, 0, 3000)
        :gen_tcp.close(client)
        IO.puts(reply)
        if action == "stop", do: wait_until_stopped(100)

      {:error, _} ->
        if action == "stop" do
          IO.puts("Hushbeam is already stopped")
        else
          IO.puts(:stderr, "Hushbeam is not running. Run hushbeam start.")
          System.halt(1)
        end
    end
  end

  defp wait_until_stopped(0), do: raise("Hub did not shut down in time")

  defp wait_until_stopped(left) do
    case connect() do
      {:ok, client} ->
        :gen_tcp.close(client)
        Process.sleep(100)
        wait_until_stopped(left - 1)

      _ ->
        :ok
    end
  end
end
