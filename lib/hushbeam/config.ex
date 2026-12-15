defmodule Hushbeam.Config do
  @moduledoc "Local operator-owned configuration. Agent IDs are permanent principals."
  def load!(dir) do
    path = Path.join(dir, "config.json")
    unless File.exists?(path), do: raise("Run elixir bin/init.exs first")
    cfg = File.read!(path) |> JSON.decode!()
    agents = Map.fetch!(cfg, "agents")

    tokens =
      for {id, a} <- agents do
        true = Regex.match?(~r/^[a-z][a-z0-9_-]{0,47}$/, id)
        true = is_list(a["teams"]) and Enum.all?(a["teams"], &is_binary/1)
        true = is_binary(a["silo"]) and a["silo"] != ""
        token = File.read!(Path.join(dir, id <> ".token")) |> String.trim()
        true = byte_size(token) >= 32
        {token, id}
      end

    true = Map.has_key?(agents, "owner") and map_size(Map.new(tokens)) == map_size(agents)
    %{agents: agents, tokens: Map.new(tokens), tools: Map.get(cfg, "tools", %{})}
  end
end
