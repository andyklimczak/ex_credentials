defmodule ExCredentials.YAML do
  @moduledoc false

  @max_depth 64
  @options [
    schema: :failsafe,
    detailed_constr: true,
    str_node_as_binary: true,
    keep_duplicate_keys: true
  ]

  @timestamp ~r/\A-?\d{4}-\d{1,2}-\d{1,2}(?:[Tt]|[ \t]+)\d{1,2}:\d\d:\d\d(?:\.\d*)?(?:[ \t]*(?:Z|[+-]\d{1,2}:?(?:\d\d)?))?\z/
  @date ~r/\A\d{4}-\d{1,2}-\d{1,2}\z/
  @sexagesimal ~r/\A[+-]?\d[\d_]*(?::[0-5]?\d){1,2}(?:\.[\d_]*)?\z/
  @float ~r/\A[+-]?(?:\d[\d_,]*\.\d*|\.\d+)(?:[eE][+-]\d+)?\z/
  @integer_patterns [
    {2, ~r/\A[+-]?0b[_,]*[01][01_,]*\z/},
    {8, ~r/\A[+-]?0[_,]*[0-7][0-7_,]*\z/},
    {16, ~r/\A[+-]?0x[_,]*[0-9A-Fa-f][0-9A-Fa-f_,]*\z/},
    {10, ~r/\A[+-]?(?:0|[1-9](?:\d|[_,]\d)*)\z/}
  ]

  def parse(text) do
    cond do
      byte_size(text) > ExCredentials.RailsFormat.max_yaml_bytes() -> {:error, :file_too_large}
      not String.valid?(text) -> {:error, :invalid_yaml}
      # yamerl merges application-wide custom constructors into every schema.
      # Reject such configuration instead of dispatching to custom code.
      Application.get_env(:yamerl, :node_mods, []) != [] -> {:error, :yaml_extensions_configured}
      true -> parse_utf8(text)
    end
  end

  defp parse_utf8(text) do
    # Let yamerl parse YAML syntax. Resolve plain scalars ourselves rather
    # than silently substituting YAML 1.2 or yamerl's YAML 1.1 for Psych's
    # resolution rules. Reject aliases and unsafe types before construction.
    tokens = :yamerl_parser.string(text, token_fun: token_validator(0, 0, %{}))
    overrides = :yamerl_parser.get_token_fun(tokens).(:overrides)

    case :yamerl_constr.string(text, @options) do
      [] ->
        {:ok, %{}}

      [yamerl_doc: node] ->
        case convert(node, overrides) do
          nil -> {:ok, %{}}
          map when is_map(map) -> {:ok, map}
          _ -> unsupported!()
        end

      _ ->
        unsupported!()
    end
  catch
    :throw, :unsupported_yaml -> {:error, :unsupported_yaml}
    # Parser errors may embed the token or source bytes.
    _, _ -> {:error, :invalid_yaml}
  end

  defp token_validator(depth, docs, overrides) do
    fn
      :overrides ->
        overrides

      {:yamerl_doc_start, _, _, _, _} when docs == 0 ->
        {:ok, token_validator(depth, 1, overrides)}

      {:yamerl_doc_start, _, _, _, _} ->
        unsupported!()

      {:yamerl_anchor, _, _, _} ->
        unsupported!()

      {:yamerl_alias, _, _, _} ->
        unsupported!()

      {:yamerl_tag_directive, _, _, _, _} ->
        unsupported!()

      {:yamerl_collection_start, _, _, _, _, _} when depth >= @max_depth ->
        unsupported!()

      {:yamerl_collection_start, _, _, {:yamerl_tag, _, _, {:non_specific, _}}, _, _} ->
        {:ok, token_validator(depth + 1, docs, overrides)}

      {:yamerl_collection_start, _, _, _, _, _} ->
        unsupported!()

      {:yamerl_collection_end, _, _, _, _} ->
        {:ok, token_validator(depth - 1, docs, overrides)}

      {:yamerl_scalar, line, column, {:yamerl_tag, _, _, {:non_specific, _}}, _, :plain, chars} ->
        case resolve_plain(List.to_string(chars)) do
          value when is_binary(value) -> :ok
          value -> {:ok, token_validator(depth, docs, Map.put(overrides, {line, column}, value))}
        end

      {:yamerl_scalar, _, _, {:yamerl_tag, _, _, {:non_specific, _}}, _, _, _} ->
        :ok

      {:yamerl_scalar, _, _, {:yamerl_tag, _, _, ~c"tag:yaml.org,2002:str"}, _, _, _} ->
        :ok

      {:yamerl_scalar, _, _, _, _, _, _} ->
        unsupported!()

      _ ->
        :ok
    end
  end

  defp resolve_plain(value) do
    case String.downcase(value, :ascii) do
      null when null in ["", "~", "null"] -> nil
      truth when truth in ["yes", "true", "on"] -> true
      falsehood when falsehood in ["no", "false", "off"] -> false
      special when special in [".nan", ".inf", "+.inf", "-.inf"] -> unsupported!()
      _ -> resolve_number(value)
    end
  end

  defp resolve_number(value) do
    cond do
      Regex.match?(@date, value) or Regex.match?(@timestamp, value) or
          Regex.match?(@sexagesimal, value) ->
        unsupported!()

      match?(<<":", _, _::binary>>, value) ->
        unsupported!()

      Regex.match?(@float, value) ->
        normalized =
          value
          |> clean_number()
          |> then(&Regex.replace(~r/\A([+-]?)\./, &1, "\\g{1}0."))
          |> then(&Regex.replace(~r/\.(?=[eE]|\z)/, &1, ".0"))

        case Float.parse(normalized) do
          {float, ""} -> float
          _ -> unsupported!()
        end

      true ->
        Enum.find_value(@integer_patterns, value, fn {base, pattern} ->
          if Regex.match?(pattern, value), do: integer(value, base)
        end)
    end
  end

  defp integer(value, base) do
    {sign, digits} =
      case clean_number(value) do
        <<?-, digits::binary>> -> {-1, digits}
        <<?+, digits::binary>> -> {1, digits}
        digits -> {1, digits}
      end

    digits = if base in [2, 16], do: binary_part(digits, 2, byte_size(digits) - 2), else: digits
    sign * String.to_integer(digits, base)
  end

  defp clean_number(value), do: String.replace(value, [",", "_"], "")

  defp convert({:yamerl_map, _, _, _, pairs}, overrides) do
    Enum.reduce(pairs, %{}, fn {key_node, value}, map ->
      key = convert(key_node, overrides)
      if not is_binary(key) or key == "<<" or Map.has_key?(map, key), do: unsupported!()
      Map.put(map, key, convert(value, overrides))
    end)
  end

  defp convert({:yamerl_seq, _, _, _, items, _}, overrides),
    do: Enum.map(items, &convert(&1, overrides))

  defp convert({:yamerl_str, _, _, [line: line, column: column], value}, overrides),
    do: Map.get(overrides, {line, column}, value)

  defp convert(_, _), do: unsupported!()
  defp unsupported!, do: throw(:unsupported_yaml)
end
