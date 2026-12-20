defmodule ExCredentials.Lookup do
  @moduledoc false

  @type key :: atom() | String.t()

  def validate([key | rest]) when is_atom(key) or is_binary(key), do: validate_tail(rest)
  def validate(key) when is_atom(key) or is_binary(key), do: :ok
  def validate(_), do: {:error, :invalid_lookup_path}

  defp validate_tail([]), do: :ok
  defp validate_tail([key | rest]) when is_atom(key) or is_binary(key), do: validate_tail(rest)
  defp validate_tail(_), do: {:error, :invalid_lookup_path}

  @spec fetch(map(), key() | [key(), ...]) :: {:ok, term()} | :error
  def fetch(data, [key | rest]) do
    with {:ok, value} <- fetch_key(data, key), do: descend(value, rest)
  end

  def fetch(data, key), do: fetch_key(data, key)

  defp descend(value, []), do: {:ok, value}
  defp descend(value, [_ | _] = rest), do: fetch(value, rest)
  defp descend(_, _), do: :error

  defp fetch_key(data, key) when is_map(data) and is_atom(key),
    do: Map.fetch(data, Atom.to_string(key))

  defp fetch_key(data, key) when is_map(data) and is_binary(key), do: Map.fetch(data, key)
  defp fetch_key(_, _), do: :error
end
