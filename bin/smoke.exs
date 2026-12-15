# Run with mix run --no-start bin/smoke.exs
dir =
  Path.join(System.tmp_dir!(), "hushbeam-" <> Base.url_encode64(:crypto.strong_rand_bytes(12)))

System.put_env("HUSHBEAM_HOME", dir)
System.put_env("HUSHBEAM_BIND", "127.0.0.1")
System.put_env("PORT", "0")

try do
  Code.require_file("init.exs", __DIR__)
  {:ok, _} = Application.ensure_all_started(:hushbeam)

  {_, pid, _, _} =
    Supervisor.which_children(Process.whereis(Hushbeam.Supervisor))
    |> Enum.find(fn {id, _, _, _} -> match?({Bandit, _}, id) end)

  {:ok, {_, port}} = ThousandIsland.listener_info(pid)
  System.put_env("HUSHBEAM_URL", "http://127.0.0.1:#{port}")
  {_, 0} = System.cmd("node", ["test/transport.mjs"], into: IO.stream())
after
  Application.stop(:hushbeam)
  File.rm_rf!(dir)
end
