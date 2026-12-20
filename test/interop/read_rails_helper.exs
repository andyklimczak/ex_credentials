# Executed by the Ruby oracle while its disposable fixture is live.
[path, key_path, kind] = System.argv()
opts = [content_path: path, key_path: key_path]

check_bytes = fn ->
  # Compare bytes without printing the plaintext on failure.
  expected_digest = IO.binread(:stdio, :eof) |> String.trim()

  with {:ok, raw} <- ExCredentials.read(opts),
       ^expected_digest <- :crypto.hash(:sha256, raw) |> Base.encode16(case: :lower) do
    :ok
  else
    _ -> raise "Rails fixture bytes differ"
  end
end

folded_strings = %{
  "keyword_first" => "on\nx",
  "keyword_last" => "x\non",
  "blank_line" => "on\n\nn",
  "unicode" => "yeſ\nx",
  "symbol_like" => ":label\ncontinuation"
}

case {kind, ExCredentials.load(opts)} do
  {"rich", {:ok, data}} ->
    expected = %{
      "region" => "local",
      "mail" => %{"enabled" => false, "address" => nil, "token" => "synthetic: café ☕"},
      "labels" => ["one", "two", %{"nested" => true}],
      "enabled" => true,
      "unicode_keywords" => %{
        "long_s_false" => false,
        "ligature_off" => false,
        "long_s_yes" => true,
        "quoted_long_s" => "falſe",
        "quoted_ligature" => "oﬀ",
        "unrelated_ligature" => "oﬃ",
        "fullwidth" => "ｏｆｆ"
      },
      "quoted" => "false",
      "folded_strings" => folded_strings,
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

    check_bytes.()

  {"empty", {:ok, data}} when data == %{} ->
    :ok

  {"unicode_edit",
   {:ok, %{"unicode_keywords" => flags, "extra" => "kept", "folded_strings" => ^folded_strings}}} ->
    unless Map.take(flags, [
             "long_s_false",
             "ligature_off",
             "long_s_yes",
             "quoted_long_s",
             "quoted_ligature"
           ]) ===
             %{
               "long_s_false" => false,
               "ligature_off" => false,
               "long_s_yes" => true,
               "quoted_long_s" => "falſe",
               "quoted_ligature" => "oﬀ"
             } do
      raise "Mix edit changed Unicode keyword resolution"
    end

    check_bytes.()

  {"escaped_unicode", {:ok, data}} ->
    expected = %{
      "one" => "alpha",
      "two" => "beta",
      "three" => "gamma",
      "quoted" => "left\u2028right",
      "block" => "first\u2029second\u2029",
      "escaped" => "left\dright",
      "nel" => "left\u0085right",
      "emoji" => "😃"
    }

    unless data === expected, do: raise("Rails Unicode fixture values differ")

    check_bytes.()

  {"flow_separators", {:ok, data}} ->
    expected = %{
      "spaced" => %{"a" => nil},
      "inline_list" => [%{"a" => nil}],
      "quoted" => %{"a" => nil},
      "quoted_list" => [%{"a" => []}],
      "omitted" => %{"a" => nil, "b" => nil},
      "null_pair" => %{"a" => nil, "b" => "c"},
      "question_value" => %{"a" => "? b", "plain" => "z ? b"},
      "question_key" => %{"? b" => "c"},
      "text" => "{a:}",
      "questions" => ["a:?", "https://example.invalid/path?q=1", "a?b"],
      "block_text" => "a:?b",
      "next_line" => %{"a" => "value"},
      "omitted_next_line" => %{"a" => nil},
      "tagged" => ["", "false"],
      "block_key" => ["value"],
      "omitted_explicit" => nil,
      "following_explicit" => "value",
      "off_line" => %{
        "plain" => "value",
        "quoted" => "value",
        "list" => ["value"],
        "-after_list" => "ok",
        "indented_list" => ["value"],
        "-after_indented" => "ok",
        "literal" => "value\n",
        "flow" => ["value"],
        "omitted" => nil,
        "dashed" => ["value", %{"nested" => "value"}, nil, "end"],
        "tail" => "ok"
      }
    }

    unless data === expected, do: raise("Rails flow mapping controls differ")

    check_bytes.()

  {"explicit_string_keys", {:ok, data}} ->
    unless data === %{"" => "shown", "identifier" => "shown", "literal\n" => "shown"},
      do: raise("Rails explicit string key controls differ")

    check_bytes.()

  {"literal_header_and_tabs", {:ok, data}} ->
    expected = %{
      "keep" => "first\n",
      "strip" => "second",
      "comment" => "third\n",
      "items" => ["left\tright"],
      "value" => "shown",
      "key" => "value",
      "tab_value" => "left\tright"
    }

    unless data === expected, do: raise("Rails literal header or tab controls differ")
    check_bytes.()

  {"bom_control", {:ok, data}} ->
    unless data === %{"port" => 443}, do: raise("Rails BOM control differs")
    check_bytes.()

  {"trailing_document_end", {:ok, data}} ->
    unless data === %{"port" => 443, "..." => "label", "notes" => "...\n"},
      do: raise("Rails trailing document marker control differs")

    check_bytes.()

  {"unsupported_yaml_bytes", {:error, :unsupported_yaml}} ->
    check_bytes.()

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
