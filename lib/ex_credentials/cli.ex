defmodule ExCredentials.CLI do
  @moduledoc false

  alias ExCredentials.{Editor, Error, Writer}

  @switches [
    environment: :string,
    content_path: :string,
    key_path: :string,
    root: :string,
    help: :boolean
  ]

  def run(command, argv) do
    with {opts, [], []} <- OptionParser.parse(argv, strict: @switches, aliases: [e: :environment]),
         true <- unique_options?(opts) do
      if opts[:help] do
        Mix.Task.run("help", ["credentials.#{command}"])
      else
        Mix.Task.run("compile")
        # Do not start the consuming app or evaluate its runtime.exs. It may
        # require credentials which this very command is about to initialize.
        case Application.ensure_all_started(:ex_credentials) do
          {:ok, _} -> dispatch(command, opts)
          {:error, _} -> fail(:startup_failed)
        end
      end
    else
      _ -> Mix.raise("invalid options; see mix help credentials.#{command}")
    end
  end

  defp unique_options?(opts) do
    keys = Keyword.keys(opts)
    keys == Enum.uniq(keys)
  end

  defp dispatch(:init, opts) do
    case Writer.init(opts) do
      :ok ->
        Mix.shell().info("Initialized encrypted credentials. Keep any master key out of Git.")

      {:error, reason} ->
        fail(reason)
    end
  end

  defp dispatch(:edit, opts) do
    with {:ok, editor} <- Editor.find() do
      case Writer.edit(opts, editor) do
        :ok -> Mix.shell().info("Saved encrypted credentials.")
        :unchanged -> Mix.shell().info("No changes to credentials.")
        {:error, reason} -> fail(reason)
      end
    else
      {:error, reason} -> fail(reason)
    end
  end

  defp dispatch(:show, opts) do
    case ExCredentials.read(opts) do
      {:ok, text} -> write_raw(text)
      {:error, reason} -> fail(reason)
    end
  end

  defp dispatch(:validate, opts) do
    case ExCredentials.load(opts) do
      {:ok, _} -> Mix.shell().info("Encrypted credentials are valid.")
      {:error, reason} -> fail(reason)
    end
  end

  defp write_raw(text) do
    # The default Unicode group leader transcodes even IO.binwrite/2's bytes.
    previous = :io.getopts(:standard_io) |> Keyword.take([:encoding])
    :ok = :io.setopts(:standard_io, encoding: :latin1)

    try do
      IO.binwrite(:stdio, text)
    after
      :io.setopts(:standard_io, previous)
    end
  end

  defp fail(reason), do: Mix.raise(Exception.message(%Error{reason: reason}))
end
