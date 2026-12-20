defmodule ExCredentials.MixProject do
  use Mix.Project

  @source_url "https://github.com/andyklimczak/ex_credentials"

  def project do
    [
      app: :ex_credentials,
      version: "0.1.0-dev",
      elixir: "~> 1.19",
      deps: [{:yamerl, "~> 0.10"}],
      description: "Read and edit Rails encrypted credentials in Elixir and Phoenix.",
      package: [licenses: ["MIT"], links: %{"GitHub" => @source_url}],
      source_url: @source_url
    ]
  end

  def application, do: [extra_applications: [:crypto]]
end
