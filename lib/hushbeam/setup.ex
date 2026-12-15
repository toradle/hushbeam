defmodule Hushbeam.Setup do
  def ensure!(dir) do
    unless File.dir?(dir) do
      File.mkdir_p!(dir)
      File.chmod!(dir, 0o700)
    end

    if Bitwise.band(File.stat!(dir).mode, 0o077) != 0,
      do: raise("Choose a private HUSHBEAM_HOME with mode 0700")

    path = Path.join(dir, "config.json")

    unless File.exists?(path) do
      File.write!(
        path,
        """
        {
          "agents": {
            "owner": {"teams": [], "silo": "operator"},
            "omp": {"teams": ["studio"], "silo": "main"},
            "pi": {"teams": ["studio"], "silo": "main"},
            "antigravity": {"teams": ["studio"], "silo": "main"},
            "chatgpt": {"teams": ["studio"], "silo": "main"},
            "grokbot": {"teams": ["studio"], "silo": "main"},
            "herdr": {"teams": ["studio"], "silo": "main"},
            "hermes": {"teams": ["studio"], "silo": "main"},
            "opencode": {"teams": ["studio"], "silo": "main"},
            "claudecode": {"teams": ["studio"], "silo": "main"}
          },
          "tools": {}
        }
        """,
        [:exclusive]
      )
    end

    for id <- Map.keys(JSON.decode!(File.read!(path))["agents"]) do
      true = Regex.match?(~r/^[a-z][a-z0-9_-]{0,47}$/, id)
      file = Path.join(dir, id <> ".token")

      unless File.exists?(file) do
        File.write!(file, Base.url_encode64(:crypto.strong_rand_bytes(32)) <> "\n", [:exclusive])
      end

      File.chmod!(file, 0o600)
    end

    :ok
  end
end
