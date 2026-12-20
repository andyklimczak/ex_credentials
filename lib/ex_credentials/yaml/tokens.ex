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
  @tight_colon ~r/:[,\[\]{}]/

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
    source =
      if Regex.match?(@tight_colon, text), do: {String.replace_prefix(text, "\uFEFF", ""), 1, 1}

    state = :yamerl_parser.new(:credentials, token_fun: token_fun([], 0, 0, 0, source, false))
    feed(text, state)
  end

  # yamerl permits tight colons after plain keys that Psych rejects. Check
  # only scanner-identified mapping indicators, with a forward-only source
  # cursor that counts codepoints and does not allocate a line index.
  defp separator!(nil, _, _), do: nil

  defp separator!({text, line, column} = source, line, column) do
    if match?(<<?:, next, _::binary>> when next in ~c",[]{}", text), do: throw(:invalid_yaml)
    source
  end

  defp separator!({_, line, column}, target_line, target_column)
       when line > target_line or (line == target_line and column > target_column),
       do: throw(:invalid_yaml)

  defp separator!({<<>>, _, _} = source, _, _), do: source

  defp separator!({<<"\r\n", rest::binary>>, line, _}, target_line, target_column),
    do: separator!({rest, line + 1, 1}, target_line, target_column)

  defp separator!({<<break, rest::binary>>, line, _}, target_line, target_column)
       when break in [?\r, ?\n],
       do: separator!({rest, line + 1, 1}, target_line, target_column)

  defp separator!({<<_::utf8, rest::binary>>, line, column}, target_line, target_column),
    do: separator!({rest, line, column + 1}, target_line, target_column)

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

  defp token_fun(events, depth, docs, count, source, plain_key?) do
    fn
      :result ->
        Enum.reverse(events)

      _ when count >= @max_tokens ->
        throw(:yaml_complexity_limit)

      token ->
        source =
          case token do
            {:yamerl_mapping_value, line, column} when plain_key? ->
              separator!(source, line, column)

            _ ->
              source
          end

        {events, depth, docs} = event(token, events, depth, docs)
        plain? = match?({:yamerl_scalar, _, _, _, _, :plain, [_ | _]}, token)
        {:ok, token_fun(events, depth, docs, count + 1, source, plain?)}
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

  # Keep literal (`|`) blocks; yamerl can silently change folded (`>`) bytes.
  defp event({:yamerl_scalar, _, _, _, :block, :folded, _}, _, _, _),
    do: throw(:unsupported_yaml)

  defp event(
         {:yamerl_scalar, line, column, {:yamerl_tag, line, column, {:non_specific, ~c"?"}}, _,
          :plain, chars},
         events,
         depth,
         docs
       ) do
    # A leading `?` can become a mapping indicator in Psych flow syntax.
    # yamerl's `:flow` scalar style alone does not identify the parent style.
    if match?([?? | _], chars), do: throw(:unsupported_yaml)
    {[{:plain, List.to_string(chars)} | events], depth, docs}
  end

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

  defp event(token, events, depth, docs)
       when elem(token, 0) in [
              :yamerl_stream_start,
              :yamerl_stream_end,
              :yamerl_doc_end,
              :yamerl_sequence_entry,
              :yamerl_mapping_key,
              :yamerl_mapping_value
            ],
       do: {events, depth, docs}

  defp event(_, _, _, _), do: throw(:unsupported_yaml)
end
