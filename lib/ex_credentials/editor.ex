defmodule ExCredentials.Editor do
  @moduledoc false

  # Use the terminal directly when available so terminal editors work. Otherwise
  # discard both streams, including diagnostics that might contain YAML. The
  # command is constant; executable, options and filename are positional argv.
  @launch """
  if ( : </dev/tty ) 2>/dev/null; then
    exec "$@" </dev/tty >/dev/tty 2>&1
  else
    exec "$@" </dev/null >/dev/null 2>&1
  fi
  """

  def find do
    command = Enum.find_value(["VISUAL", "EDITOR"], &nonblank_env/1)

    with value when is_binary(value) <- command,
         [program | args] <- OptionParser.split(value),
         executable when is_binary(executable) <- System.find_executable(program) do
      {:ok, fn path -> run(executable, args, path) end}
    else
      _ -> {:error, :editor_unavailable}
    end
  rescue
    ArgumentError -> {:error, :editor_unavailable}
  end

  defp nonblank_env(name) do
    case System.get_env(name) do
      nil -> nil
      value -> if String.trim(value) == "", do: nil, else: value
    end
  end

  defp run(executable, args, path) do
    case System.cmd(
           "/bin/sh",
           ["-c", @launch, "ex-credentials-editor", executable | args] ++ [path],
           env: [{"EX_CREDENTIALS_MASTER_KEY", nil}, {"RAILS_MASTER_KEY", nil}]
         ) do
      {_, 0} -> :ok
      _ -> {:error, :editor_failed}
    end
  rescue
    _ -> {:error, :editor_failed}
  end
end
