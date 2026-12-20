defmodule ExCredentials.YAML do
  @moduledoc false

  alias ExCredentials.YAML.Native

  @timestamp ~r/\A-?\d{4}-(?<month>\d{1,2})-(?<day>\d{1,2})(?<separator>[Tt]|[ \t]+)(?<hour>\d{1,2}):(?<minute>\d\d):(?<second>\d\d)(?:\.\d*)?(?:[ \t]*(?<zone>Z|[+-]\d{1,2}:?(?:\d\d)?))?\z/
  @offset ~r/\A[+-](?<hour>\d{1,2}):?(?<minute>\d{1,2})?\z/
  @date ~r/\A(\d{4})-(\d{1,2})-(\d{1,2})\z/
  @malformed_float ~r/\A[+-]?\.[eE][+-]\d+\z/
  # Older Psych strips integer separators before conversion. These spellings
  # either raise or differ in type across versions; quote them to keep them literal.
  @ambiguous_integer ~r/\A[+-]?0(?:[bx])?[_,]+\z/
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
      true -> decode(text)
    end
  end

  defp decode(text) do
    # libyaml recognizes document syntax; resolve only the supported data types.
    with {:module, Native} <- Code.ensure_loaded(Native),
         {:ok, events} <- Native.events(text) do
      case events do
        [] ->
          {:ok, %{}}

        [_ | _] ->
          case parse_node(events) do
            {nil, []} -> {:ok, %{}}
            {map, []} when is_map(map) -> {:ok, map}
            _ -> unsupported!()
          end
      end
    else
      {:error, reason} when reason in [:invalid_yaml, :unsupported_yaml] -> {:error, reason}
      _ -> {:error, :yaml_parser_unavailable}
    end
  catch
    :throw, :unsupported_yaml -> {:error, :unsupported_yaml}
    # Parser errors may embed source bytes; do not propagate them.
    _, _ -> {:error, :invalid_yaml}
  end

  defp resolve_plain(value) do
    if String.contains?(value, "\n"),
      do: resolve_multiline(value),
      else: resolve_single_line(value)
  end

  defp resolve_multiline(value) do
    # Psych's LF branch bypasses all other scalar types. It still attempts
    # keyword resolution for short scalars unless a line starts outside
    # this class: `on\nn` may be boolean, but `on\nx` stays a string.
    if byte_size(value) <= 20 and length(String.codepoints(value)) <= 5 and
         not Regex.match?(~r/^[^ytonf~]/imu, value) and
         Enum.any?(:binary.split(value, "\n", [:global]), &keyword_line?/1) do
      unsupported!()
    end

    value
  end

  defp resolve_single_line(value) do
    # Psych matches complete plain keywords using Unicode case insensitive
    # regexes (e.g. U+017F folds to `s` and U+FB00 folds to `ff`).
    case :string.casefold(value) do
      null when null in ["", "~", "null"] -> nil
      truth when truth in ["yes", "true", "on"] -> true
      falsehood when falsehood in ["no", "false", "off"] -> false
      special when special in [".nan", ".inf", "+.inf", "-.inf"] -> unsupported!()
      _ -> resolve_number(value)
    end
  end

  defp keyword_line?(value) do
    :string.casefold(value) in ["null", "yes", "true", "on", "no", "false", "off"]
  end

  defp resolve_number(value) do
    cond do
      date_object?(value) or timestamp_type?(value) or
        Regex.match?(@sexagesimal, value) or Regex.match?(@malformed_float, value) or
          Regex.match?(@ambiguous_integer, value) ->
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

  # Psych attempts a Gregorian date parse after the lexical check. A valid
  # date represents a Ruby Date, which we don't expose; an impossible date
  # falls back to the original string and must stay a string for us as well.
  defp date_object?(value) do
    with [_, year, month, day] <- Regex.run(@date, value),
         {:ok, _} <-
           Date.new(String.to_integer(year), String.to_integer(month), String.to_integer(day)) do
      true
    else
      _ -> false
    end
  end

  # Ruby Time accepts day 1..31 even when Date would reject that day in the
  # given month. Out-of-range time components instead fall back to strings.
  # A tab-only separator has no delimiter for Psych's later date/time split.
  defp timestamp_type?(value) do
    case Regex.named_captures(@timestamp, value) do
      nil ->
        false

      %{
        "month" => month,
        "day" => day,
        "separator" => separator,
        "hour" => hour,
        "minute" => minute,
        "second" => second,
        "zone" => zone
      } ->
        hour = String.to_integer(hour)
        minute = String.to_integer(minute)
        second = String.to_integer(second)

        String.trim(separator, "\t") == "" or
          (String.to_integer(month) in 1..12 and String.to_integer(day) in 1..31 and
             minute <= 59 and second <= 60 and
             (hour < 24 or (hour == 24 and minute == 0 and second == 0)) and valid_offset?(zone))
    end
  end

  defp valid_offset?(zone) when zone in ["", "Z"], do: true

  defp valid_offset?(zone) do
    %{"hour" => hour, "minute" => minute} = Regex.named_captures(@offset, zone)

    String.to_integer(hour) * 60 + String.to_integer(if minute == "", do: "0", else: minute) <
      1440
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

  defp parse_node([{:plain, scalar} | rest]), do: {resolve_plain(scalar), rest}
  defp parse_node([{:string, scalar} | rest]), do: {scalar, rest}
  defp parse_node([:mapping | rest]), do: parse_mapping(rest, %{})
  defp parse_node([:sequence | rest]), do: parse_sequence(rest, [])
  defp parse_node(_), do: unsupported!()

  defp parse_mapping([:end_mapping | rest], mapping), do: {mapping, rest}

  defp parse_mapping(events, mapping) do
    {key, rest} = parse_node(events)
    if not is_binary(key) or key == "<<" or Map.has_key?(mapping, key), do: unsupported!()
    {value, rest} = parse_node(rest)
    parse_mapping(rest, Map.put(mapping, key, value))
  end

  defp parse_sequence([:end_sequence | rest], values), do: {Enum.reverse(values), rest}

  defp parse_sequence(events, values) do
    {value, rest} = parse_node(events)
    parse_sequence(rest, [value | values])
  end

  defp unsupported!, do: throw(:unsupported_yaml)
end
