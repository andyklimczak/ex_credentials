defmodule ExCredentials do
  @moduledoc """
  Encrypted YAML credentials for Elixir, using the Rails credentials format.

  Configure paths in `config/config.exs` for lookups made from `runtime.exs`,
  or pass options directly to `load/1`, `load!/1` or `read/1`. The key comes from
  `EX_CREDENTIALS_MASTER_KEY`, `RAILS_MASTER_KEY`,
  or the selected key file. If both environment variables are nonblank they
  must match exactly. A present but invalid key is never replaced by a fallback.

  Use `fetch!/1` for a required path, `get/1` or `get/2` for an optional
  value, and `fetch/1` to handle missing paths and load errors explicitly.

  Each lookup reads and authenticates the file anew. Call `load/1` or `load!/1`
  once for a snapshot with string keys. Values assigned to application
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
  Like `load/1`, but returns the map directly or raises a redacted `ExCredentials.Error`.

  Use string keys when reading a snapshot. When the nesting is not guaranteed,
  use a handled map pattern or a `fetch/1` lookup; `get_in/2` assumes traversable
  values and can raise with details about an unexpected intermediate value.
  """
  @spec load!([option()]) :: map()
  def load!(opts \\ []) do
    case load(opts) do
      {:ok, data} -> data
      {:error, reason} -> raise Error, reason: reason
    end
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

  @doc """
  Returns the value, including `nil` for an explicit YAML null.
  Raises a redacted `ExCredentials.Error` for a missing path or failed lookup.
  """
  @spec fetch!(path()) :: term()
  def fetch!(path) do
    case fetch(path) do
      {:ok, value} -> value
      :error -> raise Error, reason: :missing_credential
      {:error, reason} -> raise Error, reason: reason
    end
  end

  @doc """
  Returns the value or, for a missing path, `default` (which defaults to `nil`).

  Explicit `nil` and `false` values are preserved. Invalid paths and loading
  failures raise `ExCredentials.Error`. Use `fetch/1` to handle errors explicitly.
  """
  @spec get(path(), term()) :: term()
  def get(path, default \\ nil) do
    case fetch(path) do
      {:ok, value} -> value
      :error -> default
      {:error, reason} -> raise Error, reason: reason
    end
  end
end
