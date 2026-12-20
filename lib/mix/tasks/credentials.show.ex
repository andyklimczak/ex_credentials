defmodule Mix.Tasks.Credentials.Show do
  use Mix.Task

  @shortdoc "Prints the authenticated credentials as plaintext"
  @moduledoc """
  Prints the decrypted bytes without validating YAML. Never run this in CI,
  recorded sessions, or shared terminals.

      mix credentials.show [--environment ENV | -e ENV]

  Use `--root`, `--content-path` or `--key-path` to override the locations.
  Environment file selection uses the same fallback rules as runtime reads.
  """

  @impl Mix.Task
  def run(argv), do: ExCredentials.CLI.run(:show, argv)
end
