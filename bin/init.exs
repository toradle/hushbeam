unless Code.ensure_loaded?(Hushbeam.Setup),
  do: Code.require_file("../lib/hushbeam/setup.ex", __DIR__)

dir = System.get_env("HUSHBEAM_HOME", ".hushbeam")
Hushbeam.Setup.ensure!(dir)
IO.puts("Ready. Console token is in #{dir}/owner.token. Keep this directory private.")
