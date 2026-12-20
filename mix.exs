defmodule ExCredentials.MixProject do
  use Mix.Project

  @source_url "https://github.com/andyklimczak/ex_credentials"

  def project do
    [
      app: :ex_credentials,
      version: "0.1.0",
      elixir: "~> 1.19",
      deps: [{:yamerl, "~> 0.10.0"}, {:ex_doc, "~> 0.40.5", only: :dev, runtime: false}],
      description:
        "Encrypted YAML credentials for Elixir with bidirectional Rails compatibility.",
      package: [
        files: ~w(lib mix.exs README.md LICENSE CHANGELOG.md CONTRIBUTING.md SECURITY.md),
        licenses: ["MIT"],
        links: %{"GitHub" => @source_url}
      ],
      docs: [
        main: "readme",
        extras: ["README.md", "CHANGELOG.md", "CONTRIBUTING.md", "SECURITY.md"],
        source_ref: "master"
      ],
      source_url: @source_url
    ]
  end

  def application, do: [extra_applications: [:crypto]]
end
