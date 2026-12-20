defmodule Mix.Tasks.Credentials.Edit do
  use Mix.Task

  @shortdoc "Edits encrypted credentials with VISUAL or EDITOR"
  @moduledoc """
  Opens existing authenticated credentials in `VISUAL` or `EDITOR` and saves
  the exact edited bytes if the editor succeeds and the YAML is valid. Use a
  blocking editor command, for example `EDITOR='code --wait'`.

      mix credentials.edit [--environment ENV | -e ENV]

  Use `--root`, `--content-path` or `--key-path` to override the locations.
  With an environment selected this command edits the environment's files
  explicitly. Run `mix credentials.init` first if they do not exist.
  """

  @impl Mix.Task
  def run(argv), do: ExCredentials.CLI.run(:edit, argv)
end
