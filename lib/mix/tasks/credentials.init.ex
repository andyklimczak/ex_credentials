defmodule Mix.Tasks.Credentials.Init do
  use Mix.Task

  @shortdoc "Initializes a new encrypted credentials file"
  @moduledoc """
  Initializes empty Rails-compatible encrypted YAML. An existing credentials
  file is never overwritten. Uses the selected master key or generates a new
  key file if neither a key file nor an environment key is available.

      mix credentials.init [--environment ENV | -e ENV]

  Use `--root`, `--content-path` or `--key-path` to override the locations.
  If an environment is selected, this command targets its specific paths,
  not the shared fallbacks. Set `EX_CREDENTIALS_MASTER_KEY` (or
  `RAILS_MASTER_KEY`) to use a key without creating a key file.
  """

  @impl Mix.Task
  def run(argv), do: ExCredentials.CLI.run(:init, argv)
end
