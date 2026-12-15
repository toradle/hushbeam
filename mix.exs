defmodule Hushbeam.MixProject do
  use Mix.Project

  def project do
    [
      app: :hushbeam,
      version: "0.2.0",
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: [{:bandit, "~> 1.16"}, {:plug, "~> 1.18"}]
    ]
  end

  def application do
    [extra_applications: [:logger, :crypto, :ssl, :inets], mod: {Hushbeam.Application, []}]
  end
end
