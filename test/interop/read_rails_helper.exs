# Executed by the Ruby oracle while its disposable fixture is live.
[path, key_path, kind] = System.argv()
opts = [content_path: path, key_path: key_path]

case {kind, ExCredentials.load(opts)} do
  {"rich", {:ok, data}} ->
    expected = %{
      "region" => "local",
      "mail" => %{"enabled" => false, "address" => nil, "token" => "synthetic: café ☕"},
      "labels" => ["one", "two", %{"nested" => true}],
      "enabled" => true,
      "quoted" => "false",
      "scalars" => %{
        "number" => 1000,
        "plus" => "+",
        "decimal" => -0.125,
        "ratio" => 100.0,
        "clock_label" => "12:34/status",
        "date_label" => "2026-10-15 backup",
        "invalid_date" => "2026-02-30",
        "date_without_padding" => "2026-2-30",
        "invalid_leap_day" => "2025-02-29",
        "invalid_timestamp" => "2026-01-01T24:01:00Z",
        "invalid_timestamp_without_zone" => "2026-01-32 00:00:00",
        "invalid_timestamp_mixed_separator" => "2026-01-01 \t24:01:00Z",
        "exponent_literal" => ".e+5",
        "dot_literal" => "+.",
        "y" => "n"
      },
      "multiline" => "first line\nsecond line\n",
      "long" => String.duplicate("café", 80)
    }

    unless data === expected, do: raise("Rails fixture values differ")

    # Compare the actual bytes without printing the plaintext on failure.
    expected_digest = IO.binread(:stdio, :eof) |> String.trim()

    with {:ok, raw} <- ExCredentials.read(opts),
         ^expected_digest <- :crypto.hash(:sha256, raw) |> Base.encode16(case: :lower) do
      :ok
    else
      _ -> raise "Rails fixture bytes differ"
    end

  {"empty", {:ok, data}} when data == %{} ->
    :ok

  {"unicode_lines", {:ok, data}} ->
    expected = %{
      "one" => "alpha",
      "two" => "beta",
      "three" => "gamma",
      "quoted" => "left\u2028right",
      "block" => "first\u2029second\u2029",
      "escaped" => "left\dright"
    }

    unless data === expected, do: raise("Rails Unicode fixture values differ")

    with {:ok, raw} <- ExCredentials.read(opts),
         expected_digest <- IO.binread(:stdio, :eof) |> String.trim(),
         ^expected_digest <- :crypto.hash(:sha256, raw) |> Base.encode16(case: :lower) do
      :ok
    else
      _ -> raise "Rails Unicode fixture bytes differ"
    end

  {"unsupported_yaml", {:error, :unsupported_yaml}} ->
    :ok

  {"invalid_yaml", {:error, :invalid_yaml}} ->
    :ok

  {"unsupported_payload", {:error, :unsupported_payload}} ->
    :ok

  {"authentication_failed", {:error, :authentication_failed}} ->
    :ok

  {"invalid_message", {:error, :invalid_message}} ->
    :ok

  {"missing_key", {:error, :missing_key}} ->
    :ok

  _ ->
    raise "unexpected result from authenticated credentials reader"
end
