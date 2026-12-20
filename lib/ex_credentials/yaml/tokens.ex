defmodule ExCredentials.YAML.Tokens do
  @moduledoc false

  require Record

  # The parser API does not expose warnings. Pin yamerl and read its record
  # via the shipped header so warning-only recoveries cannot accept bad YAML.
  Record.defrecordp(
    :parser,
    :yamerl_parser,
    Record.extract(:yamerl_parser, from_lib: "yamerl/include/internal/yamerl_parser.hrl")
    |> Keyword.replace!(:stream_state, nil)
  )

  @max_depth 64
  @max_tokens 100_000
  @chunk_bytes 16_384
  @timeout 5_000
  @heap_words 12_000_000
  @raw_controls ~r/[^\x09\x0A\x0D\x20-\x7E\x85\x{A0}-\x{D7FF}\x{E000}-\x{FFFD}\x{10000}-\x{10FFFF}]/u
  @surrogate_escape ~r/(?<!\\)(?:\\\\)*+\\(?:u|U0000)[dD][89a-fA-F][[:xdigit:]]{2}/
  @leading_tab ~r/(?:\A(?:\x{FEFF})?|[\r\n]) *+\t/u
  @flow_delimiters ~c",[]{}"
  @indicator_tab ~r/\A[-?:] *\t/
  @literal_header ~r/\A\|(?:[+-][1-9]?|[1-9][+-]?)?[ \t]*(?:[#\r\n]|\z)/

  def decode(text, build) do
    cond do
      Regex.match?(@raw_controls, text) or Regex.match?(@surrogate_escape, text) ->
        {:error, :invalid_yaml}

      String.contains?(text, ["\u0085", "\u2028", "\u2029"]) or Regex.match?(@leading_tab, text) ->
        {:error, :unsupported_yaml}

      true ->
        bounded(fn -> tokenize(text) |> build.() end)
    end
  end

  defp bounded(fun) do
    caller = self()
    reply = make_ref()

    {pid, monitor} =
      :erlang.spawn_opt(
        fn -> send(caller, {reply, safely(fun)}) end,
        [:monitor, {:max_heap_size, %{size: @heap_words, kill: true, error_logger: false}}]
      )

    spawn(fn -> watch(caller, pid) end)

    receive do
      {^reply, result} ->
        Process.demonitor(monitor, [:flush])
        result

      {:DOWN, ^monitor, :process, ^pid, _} ->
        {:error, :yaml_complexity_limit}
    end
  end

  defp watch(caller, worker) do
    caller_ref = Process.monitor(caller)
    worker_ref = Process.monitor(worker)

    receive do
      {:DOWN, ^worker_ref, :process, ^worker, _} -> :ok
      {:DOWN, ^caller_ref, :process, ^caller, _} -> Process.exit(worker, :kill)
    after
      @timeout -> Process.exit(worker, :kill)
    end
  end

  defp safely(fun) do
    fun.()
  catch
    :throw, reason when reason in [:unsupported_yaml, :invalid_yaml, :yaml_complexity_limit] ->
      {:error, reason}

    # yamerl exceptions and stack traces can hold source text.
    _, _ ->
      {:error, :invalid_yaml}
  end

  defp tokenize(text) do
    # yamerl strips the initial BOM before checking for `---`; Psych can
    # instead treat the marker as plain content on that same line.
    if match?("\uFEFF---", text) or
         match?(<<"\uFEFF---", next, _::binary>> when next in ~c" \t\r\n", text),
       do: throw(:invalid_yaml)

    without_bom = String.replace_prefix(text, "\uFEFF", "")

    # yamerl emits no event for a document-end marker before the first
    # document. Check just the preamble; trailing markers are unaffected.
    if :binary.match(without_bom, "...") != :nomatch and leading_end?(without_bom, true),
      do: throw(:invalid_yaml)

    callback = token_fun([], 0, 0, 0, {{without_bom, 1, 1}, [], nil})
    feed(text, :yamerl_parser.new(:credentials, token_fun: callback))
  end

  defp leading_end?("...", true), do: true
  defp leading_end?(<<"...", next, _::binary>>, true) when next in ~c" \t\r\n", do: true

  defp leading_end?(<<newline, rest::binary>>, _) when newline in [?\r, ?\n],
    do: leading_end?(rest, true)

  defp leading_end?(<<space, rest::binary>>, _) when space in [?\s, ?\t],
    do: leading_end?(rest, false)

  defp leading_end?(<<"\uFEFF", rest::binary>>, _), do: leading_end?(rest, false)

  defp leading_end?(<<?#, rest::binary>>, _) do
    case :binary.match(rest, ["\n", "\r"]) do
      {offset, 1} ->
        next = offset + 1
        leading_end?(binary_part(rest, next, byte_size(rest) - next), true)

      :nomatch ->
        false
    end
  end

  defp leading_end?(_, _), do: false

  # The forward-only cursor uses yamerl's codepoint columns and does not
  # allocate a line index. Only actual separators (not the tokens yamerl
  # synthesizes for omitted colons) need the source checks.
  defp seek!({_, line, column} = source, line, column), do: source

  defp seek!({_, line, column}, target_line, target_column)
       when line > target_line or (line == target_line and column > target_column),
       do: throw(:invalid_yaml)

  defp seek!({<<>>, _, _} = source, _, _), do: source

  defp seek!({<<"\r\n", rest::binary>>, line, _}, target_line, target_column),
    do: seek!({rest, line + 1, 1}, target_line, target_column)

  defp seek!({<<break, rest::binary>>, line, _}, target_line, target_column)
       when break in [?\r, ?\n],
       do: seek!({rest, line + 1, 1}, target_line, target_column)

  defp seek!({<<_::utf8, rest::binary>>, line, column}, target_line, target_column),
    do: seek!({rest, line, column + 1}, target_line, target_column)

  defp syntax({:yamerl_collection_start, line, column, _, style, kind}, {source, parents, prev}) do
    value_indent!({style, kind}, line, column, parents, prev)
    {source, [{style, kind, column} | parents], nil}
  end

  defp syntax({:yamerl_collection_end, _, _, _, _}, {source, [_ | parents], _}),
    do: {source, parents, nil}

  defp syntax(
         {:yamerl_sequence_entry, line, column},
         {source, [{:block, :sequence, _} | _] = parents, _}
       ) do
    source = block_indicator!(source, line, column)
    {source, parents, {:value, line}}
  end

  # A mapping inside a block sequence must start after a dash as a nested
  # collection, not appear directly among that sequence's entries.
  defp syntax({:yamerl_mapping_key, _, _}, {_, [{:block, :sequence, _} | _], _}),
    do: throw(:invalid_yaml)

  # yamerl can start an explicit flow key without a separating comma, and
  # does not emit comma tokens. Keep flow mappings to implicit keys.
  defp syntax({:yamerl_mapping_key, line, column}, {source, [{:flow, _, _} | _] = parents, _}) do
    {text, _, _} = source = seek!(source, line, column)
    if match?(<<??, _::binary>>, text), do: throw(:unsupported_yaml)
    {source, parents, nil}
  end

  defp syntax(
         {:yamerl_mapping_key, line, column},
         {source, [{:block, :mapping, _} | _] = parents, _}
       ) do
    {text, _, _} = source = block_indicator!(source, line, column)
    prev = if match?(<<??, _::binary>>, text), do: {:key, line}
    {source, parents, prev}
  end

  defp syntax({:yamerl_scalar, line, column, tag, _, style, chars}, {source, parents, prev}) do
    if style != :plain or chars != [], do: value_indent!(style, line, column, parents, prev)
    source = string_tag_source!(tag, style, chars, source, parents, prev)
    source = if style == :literal, do: literal_source!(source, line, column), else: source

    # Psych treats `:?` as syntax even within unquoted flow scalar text.
    if inline?(parents) and style == :plain do
      if colon_question?(chars), do: throw(:invalid_yaml)
      if match?([?: | _], chars), do: throw(:unsupported_yaml)
    end

    {source, parents, {:scalar, line, style}}
  end

  defp syntax(
         {:yamerl_mapping_value, line, column},
         {source, parents, {:scalar, key_line, style}}
       ) do
    {text, _, _} = source = seek!(source, line, column)
    inline? = inline?(parents)

    # A colon at the block mapping's indentation is the explicit value
    # indicator. Unlike an ordinary `key:` separator, it disallows tabs.
    if match?([{:block, :mapping, ^column} | _], parents), do: reject_indicator_tab!(text)

    case text do
      <<?:, next, _::binary>>
      when next in @flow_delimiters and (not inline? or style == :plain) ->
        throw(:invalid_yaml)

      <<?:, _::binary>> when inline? and key_line != line ->
        throw(:unsupported_yaml)

      <<?:, _::binary>> ->
        {source, parents, {:value, line}}

      _ ->
        {source, parents, :omitted_value}
    end
  end

  defp syntax(_, {source, parents, _}), do: {source, parents, nil}

  defp inline?([{:flow, _, _} | _]), do: true
  defp inline?(_), do: false

  defp block_indicator!(source, line, column) do
    {text, _, _} = source = seek!(source, line, column)
    reject_indicator_tab!(text)
    source
  end

  defp reject_indicator_tab!(text) do
    if Regex.match?(@indicator_tab, text), do: throw(:invalid_yaml)
  end

  # Modifiers must be adjacent to the literal indicator, not separated
  # from it (or each other) by whitespace.
  defp literal_source!(source, line, column) do
    {text, _, _} = source = seek!(source, line, column)
    unless Regex.match?(@literal_header, text), do: throw(:invalid_yaml)
    source
  end

  # A block node after a key, colon or dash on a preceding line must be
  # indented. Psych permits an equal-indent literal indicator and an
  # indentless block list used as a mapping value.
  defp value_indent!(node, line, column, [{:block, parent, indent} | _], {role, sep_line})
       when role in [:key, :value] and line > sep_line and column <= indent do
    allowed? =
      node in [:literal, :folded] or
        (role == :value and parent == :mapping and node == {:block, :sequence})

    unless column == indent and allowed?, do: throw(:invalid_yaml)
  end

  # A synthesized mapping-value separator may introduce only an empty
  # value, never another node (e.g. a misindented explicit key).
  defp value_indent!(_, _, _, [{:block, :mapping, _} | _], :omitted_value),
    do: throw(:invalid_yaml)

  defp value_indent!(_, _, _, _, _), do: :ok

  # yamerl normalizes several spellings to the string tag, even when the
  # source has no separating whitespace. Keep only an explicit `!!str`
  # followed by a scalar; `!!str ""` is the unambiguous empty form.
  defp string_tag_source!(
         {:yamerl_tag, line, column, ~c"tag:yaml.org,2002:str"},
         style,
         chars,
         source,
         parents,
         prev
       ) do
    value_indent!(:tag, line, column, parents, prev)
    {text, _, _} = source = seek!(source, line, column)

    if match?(<<"!!str", ws, _::binary>> when ws in ~c" \t\r\n", text) and
         (style != :plain or chars != []),
       do: source,
       else: throw(:unsupported_yaml)
  end

  defp string_tag_source!(_, _, _, source, _, _), do: source

  defp colon_question?([?:, ?? | _]), do: true
  defp colon_question?([_ | rest]), do: colon_question?(rest)
  defp colon_question?([]), do: false

  defp feed(<<chunk::binary-size(@chunk_bytes), rest::binary>>, state) do
    {:continue, state} = :yamerl_parser.next_chunk(state, chunk)
    check_state!(state)
    feed(rest, state)
  end

  defp feed(last, state) do
    state = :yamerl_parser.last_chunk(state, last)
    check_state!(state)

    if parser(state, :last_anchor) != :undefined or parser(state, :last_tag) != :undefined,
      do: throw(:unsupported_yaml)

    :yamerl_parser.get_token_fun(state).(:result)
  end

  defp check_state!(parser(errors: errors, parent_colls: parents, tks_queued: queued)) do
    if errors != [], do: throw(:invalid_yaml)
    # Sample the scanner between chunks; depth/count on emitted tokens and
    # the worker's heap and deadline also apply when tokens are delayed.
    if length(parents) > @max_depth, do: throw(:unsupported_yaml)
    if queued > @max_tokens, do: throw(:yaml_complexity_limit)
  end

  defp token_fun(events, depth, docs, count, state) do
    fn
      :result ->
        Enum.reverse(events)

      _ when count >= @max_tokens ->
        throw(:yaml_complexity_limit)

      token ->
        state = syntax(token, state)
        {events, depth, docs} = event(token, events, depth, docs)
        {:ok, token_fun(events, depth, docs, count + 1, state)}
    end
  end

  defp event({:yamerl_doc_start, _, _, _, _}, events, 0, 0), do: {events, 0, 1}

  defp event(
         {:yamerl_collection_start, line, column,
          {:yamerl_tag, line, column, {:non_specific, ~c"?"}}, _, kind},
         events,
         depth,
         docs
       )
       when depth < @max_depth and kind in [:mapping, :sequence],
       do: {[kind | events], depth + 1, docs}

  defp event({:yamerl_collection_end, _, _, _, :mapping}, events, depth, docs),
    do: {[:end_mapping | events], depth - 1, docs}

  defp event({:yamerl_collection_end, _, _, _, :sequence}, events, depth, docs),
    do: {[:end_sequence | events], depth - 1, docs}

  # With no separator at EOF yamerl can scan bare indicators as text.
  defp event({:yamerl_scalar, _, _, _, _, :plain, chars}, _, _, _)
       when chars in [~c"-", ~c"?", ~c":"],
       do: throw(:unsupported_yaml)

  defp event({:yamerl_scalar, _, _, _, _, :plain, [indicator | _]}, _, _, _)
       when indicator in [?%, ?@, ?`],
       do: throw(:invalid_yaml)

  # A leading `?` can become a mapping indicator in Psych flow syntax.
  defp event({:yamerl_scalar, _, _, _, _, :plain, [?? | _]}, _, _, _),
    do: throw(:unsupported_yaml)

  # Keep literal (`|`) blocks; yamerl can silently change folded (`>`) bytes.
  defp event({:yamerl_scalar, _, _, _, :block, :folded, _}, _, _, _),
    do: throw(:unsupported_yaml)

  defp event(
         {:yamerl_scalar, line, column, {:yamerl_tag, line, column, {:non_specific, ~c"?"}}, _,
          :plain, chars},
         events,
         depth,
         docs
       ),
       do: {[{:plain, List.to_string(chars)} | events], depth, docs}

  defp event(
         {:yamerl_scalar, line, column, {:yamerl_tag, line, column, {:non_specific, ~c"!"}}, _,
          substyle, chars},
         events,
         depth,
         docs
       )
       when substyle in [:single_quoted, :double_quoted, :literal],
       do: {[{:string, List.to_string(chars)} | events], depth, docs}

  defp event(
         {:yamerl_scalar, _, _, {:yamerl_tag, _, _, ~c"tag:yaml.org,2002:str"}, _, _, chars},
         events,
         depth,
         docs
       ),
       do: {[{:string, List.to_string(chars)} | events], depth, docs}

  defp event({:yamerl_yaml_directive, _, _, version}, _, _, _)
       when version in [{1, 1}, {1, 2}],
       do: throw(:unsupported_yaml)

  defp event({:yamerl_yaml_directive, _, _, _}, _, _, _), do: throw(:invalid_yaml)

  # Preserve structural markers: yamerl can emit a key marker without a
  # node, and dropping it would silently remove that key from the document.
  defp event({:yamerl_mapping_key, _, _}, events, depth, docs),
    do: {[:key | events], depth, docs}

  defp event({:yamerl_mapping_value, _, _}, events, depth, docs),
    do: {[:value | events], depth, docs}

  defp event({:yamerl_sequence_entry, _, _}, events, depth, docs),
    do: {[:entry | events], depth, docs}

  defp event(token, events, depth, docs)
       when elem(token, 0) in [:yamerl_stream_start, :yamerl_stream_end, :yamerl_doc_end],
       do: {events, depth, docs}

  defp event(_, _, _, _), do: throw(:unsupported_yaml)
end
