defmodule Mix.Tasks.Credentials.Validate do
  use Mix.Task

  @shortdoc "Authenticates and validates encrypted credentials without printing values"
  @moduledoc """
  Checks the key, Rails envelope, authentication, and supported YAML. Prints
  no credential values, either on success or on failure.

      mix credentials.validate [--environment ENV | -e ENV]

  Use `--root`, `--content-path` or `--key-path` to override the locations.
  Environment file selection uses the same fallback rules as runtime reads.
  """

  @impl Mix.Task
  def run(argv), do: ExCredentials.CLI.run(:validate, argv)
end
