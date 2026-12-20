defmodule ExCredentials do
  @moduledoc """
  Encrypted YAML credentials for Elixir, using the Rails credentials format.

  Configure paths in `config/config.exs` for lookups made from `runtime.exs`,
  or pass options directly to `load/1` and `read/1`. The key comes from
  `EX_CREDENTIALS_MASTER_KEY`, `RAILS_MASTER_KEY`,
  or the selected key file. If both environment variables are nonblank they
  must match exactly. A present but invalid key is never replaced by a fallback.

  Each call reads and authenticates the file anew. Call `load/1` once and keep
  the returned map if you need a snapshot. Values assigned to application
  configuration in `runtime.exs` are not updated when credentials change.
  """

  alias ExCredentials.{Error, Lookup, RailsFormat, Source, YAML}

  @typedoc "A string or atom naming one key. File keys always remain strings."
  @type key :: String.t() | atom()
  @type path :: key() | [key(), ...]
  @type option ::
          {:root, String.t()}
          | {:environment, String.t() | atom()}
          | {:content_path, String.t()}
          | {:key_path, String.t()}
  @type failure :: {:error, atom()}

  @doc """
  Reads and parses the credentials into a map with string keys.

  Options override `config :ex_credentials, :credentials`. Relative paths
  are resolved under `:root` (default: the process working directory).
  When `:environment` is set, the environment file and key are selected
  independently if present; otherwise their shared defaults are used.
  `:content_path` and `:key_path` override those choices individually.
  """
  @spec load([option()]) :: {:ok, map()} | failure()
  def load(opts \\ []) do
    with {:ok, text} <- read(opts), do: YAML.parse(text)
  end

  @doc """
  Returns the authenticated, unparsed YAML bytes. Treat the result as secret.

  Accepts the same options as `load/1`. Use `load/1` to validate YAML syntax
  and the supported data types.
  """
  @spec read([option()]) :: {:ok, binary()} | failure()
  def read(opts \\ []) do
    with {:ok, paths} <- Source.resolve(opts),
         {:ok, key} <- Source.key(paths.key_path),
         {:ok, encrypted} <- Source.ciphertext(paths.content_path) do
      RailsFormat.decrypt(encrypted, key)
    end
  end

  @doc "Returns `{:ok, value}`, `:error` for a missing path, or `{:error, reason}` for an invalid path or failed load."
  @spec fetch(path()) :: {:ok, term()} | :error | failure()
  def fetch(path) do
    with :ok <- Lookup.validate(path), {:ok, data} <- load(), do: Lookup.fetch(data, path)
  end

  @doc "Returns the value, or raises a redacted `ExCredentials.Error`."
  @spec fetch!(path()) :: term()
  def fetch!(path) do
    case fetch(path) do
      {:ok, value} -> value
      :error -> raise Error, reason: :missing_credential
      {:error, reason} -> raise Error, reason: reason
    end
  end

  @doc "Returns the default only for a missing path. Loading failures raise `ExCredentials.Error`."
  @spec get(path(), term()) :: term()
  def get(path, default) do
    case fetch(path) do
      {:ok, value} -> value
      :error -> default
      {:error, reason} -> raise Error, reason: reason
    end
  end
end
