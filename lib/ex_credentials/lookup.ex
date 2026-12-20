defmodule ExCredentials.Lookup do
  @moduledoc false

  @type key :: atom() | String.t()

  @spec fetch(map(), key() | [key(), ...]) :: {:ok, term()} | :error
  def fetch(data, path) when is_map(data) and is_list(path) and path != [] do
    Enum.reduce_while(path, {:ok, data}, fn key, {:ok, current} ->
      case fetch_key(current, key) do
        :error -> {:halt, :error}
        found -> {:cont, found}
      end
    end)
  end

  def fetch(data, key), do: fetch_key(data, key)

  defp fetch_key(data, key) when is_map(data) and is_atom(key),
    do: Map.fetch(data, Atom.to_string(key))

  defp fetch_key(data, key) when is_map(data) and is_binary(key), do: Map.fetch(data, key)
  defp fetch_key(_, _), do: :error
end
