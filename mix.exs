defmodule ExCredentials.MixProject do
  use Mix.Project

  @source_url "https://github.com/andyklimczak/ex_credentials"
  @guides ~w(README.md guides/usage.md CHANGELOG.md CONTRIBUTING.md SECURITY.md)

  def project do
    [
      app: :ex_credentials,
      version: "0.1.1",
      elixir: "~> 1.19",
      deps: [
        {:yamerl, "== 0.10.0", runtime: false},
        {:ex_doc, "~> 0.40.5", only: :dev, runtime: false}
      ],
      description:
        "Encrypted YAML credentials for Elixir with bidirectional Rails compatibility.",
      package: [
        files: ~w(lib mix.exs LICENSE) ++ @guides,
        licenses: ["MIT"],
        links: %{"GitHub" => @source_url}
      ],
      docs: [
        main: "readme",
        extras: @guides,
        source_ref: System.get_env("EX_CREDENTIALS_DOCS_REF", "master")
      ],
      source_url: @source_url
    ]
  end

  # Include yamerl's BEAMs in releases without starting its configurable
  # constructor application. The scanner does not use that application state.
  def application, do: [extra_applications: [:crypto], included_applications: [:yamerl]]
end
