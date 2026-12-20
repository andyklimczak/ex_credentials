defmodule ExCredentials.Source do
  @moduledoc false

  alias ExCredentials.RailsFormat

  @variables ["EX_CREDENTIALS_MASTER_KEY", "RAILS_MASTER_KEY"]
  @allowed [:root, :environment, :content_path, :key_path]
  @max_key_file 4096

  def resolve(opts, mode \\ :runtime) do
    config = Application.get_env(:ex_credentials, :credentials, [])

    with :ok <- validate(config), :ok <- validate(opts) do
      effective = Keyword.merge(config, opts)

      with {:ok, cwd} <- File.cwd() do
        root = Path.expand(Keyword.get(effective, :root, cwd), cwd)
        env = effective[:environment]

        {:ok,
         %{
           content_path:
             path(
               effective[:content_path],
               root,
               env,
               mode,
               "config/credentials.yml.enc",
               ".yml.enc"
             ),
           key_path: path(effective[:key_path], root, env, mode, "config/master.key", ".key")
         }}
      else
        _ -> {:error, :invalid_options}
      end
    end
  end

  defp validate(opts) do
    if Keyword.keyword?(opts) and Enum.all?(opts, &valid_option?/1),
      do: :ok,
      else: {:error, :invalid_options}
  end

  defp valid_option?({:environment, env}) when is_atom(env) and not is_nil(env),
    do: valid_option?({:environment, Atom.to_string(env)})

  defp valid_option?({:environment, env}) when is_binary(env),
    do: Regex.match?(~r/\A[a-zA-Z0-9][a-zA-Z0-9_-]*\z/, env)

  defp valid_option?({option, value}) when option in @allowed and option != :environment,
    do:
      is_binary(value) and value != "" and String.valid?(value) and
        not String.contains?(value, <<0>>)

  defp valid_option?(_), do: false

  defp path(override, root, _env, _mode, _shared, _suffix) when is_binary(override),
    do: Path.expand(override, root)

  defp path(nil, root, nil, _mode, shared, _suffix), do: Path.join(root, shared)

  defp path(nil, root, env, mode, shared, suffix) do
    specific = Path.join(root, "config/credentials/#{env}#{suffix}")

    # Only an absent path falls back. Inaccessible files, directories and
    # dangling symlinks must not silently select a different set of secrets.
    if mode == :runtime and File.lstat(specific) == {:error, :enoent},
      do: Path.join(root, shared),
      else: specific
  end

  def env_key do
    [elixir, rails] = Enum.map(@variables, &nonblank_env/1)

    case {elixir, rails} do
      {nil, nil} -> :absent
      {key, nil} -> RailsFormat.decode_key(key)
      {nil, key} -> RailsFormat.decode_key(key)
      {key, key} -> RailsFormat.decode_key(key)
      _ -> {:error, :conflicting_key_sources}
    end
  end

  defp nonblank_env(variable) do
    case System.get_env(variable) do
      nil -> nil
      value -> if String.trim(value) == "", do: nil, else: value
    end
  end

  def key(path) do
    case env_key() do
      :absent -> key_file(path)
      result -> result
    end
  end

  def key_file(path) do
    case bounded_read(path, @max_key_file) do
      {:ok, key} -> key |> RailsFormat.trim_ascii() |> RailsFormat.decode_key()
      {:error, :enoent} -> {:error, :missing_key}
      {:error, :too_large} -> {:error, :invalid_key}
      {:error, _} -> {:error, :key_unreadable}
    end
  end

  def ciphertext(path) do
    case bounded_read(path, RailsFormat.max_envelope_bytes()) do
      {:ok, _} = result -> result
      {:error, :enoent} -> {:error, :missing_file}
      {:error, :too_large} -> {:error, :file_too_large}
      {:error, _} -> {:error, :file_unreadable}
    end
  end

  def bounded_read(path, limit) do
    with {:ok, %{type: :regular, size: size}} <- File.stat(path),
         true <- size <= limit,
         {:ok, file} <- :file.open(path, [:read, :binary, :raw]) do
      try do
        case :file.read(file, limit + 1) do
          :eof -> {:ok, ""}
          {:ok, data} when byte_size(data) <= limit -> {:ok, data}
          {:ok, _} -> {:error, :too_large}
          {:error, _} = error -> error
        end
      after
        :file.close(file)
      end
    else
      {:ok, _} -> {:error, :not_regular}
      false -> {:error, :too_large}
      {:error, _} = error -> error
    end
  end
end
