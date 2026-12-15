defmodule Hushbeam.Application do
  use Application
  @impl true
  def start(_, _) do
    children =
      if Application.fetch_env!(:hushbeam, :serve) do
        dir = System.get_env("HUSHBEAM_HOME", ".hushbeam")
        local? = System.get_env("HUSHBEAM_CLI") == "1"
        if local?, do: Hushbeam.Setup.ensure!(dir)
        cfg = Hushbeam.Config.load!(dir)
        port = System.get_env("PORT", "4180") |> String.to_integer()

        {:ok, ip} =
          System.get_env("HUSHBEAM_BIND", "127.0.0.1")
          |> String.to_charlist()
          |> :inet.parse_address()

        [
          {Task.Supervisor, name: Hushbeam.Jobs},
          {Hushbeam.Hub, name: Hushbeam.Hub, config: cfg, file: Path.join(dir, "state.json")},
          {Bandit,
           plug: Hushbeam.Router,
           ip: ip,
           port: port,
           thousand_island_options: [read_timeout: 35_000]}
        ] ++ if(local?, do: [{Hushbeam.Local, {ip, port}}], else: [])
      else
        []
      end

    Supervisor.start_link(children, strategy: :one_for_one, name: Hushbeam.Supervisor)
  end
end
