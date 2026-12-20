defmodule ExCredentials.RailsFormat do
  @moduledoc false

  @nonce_size 12
  @tag_size 16
  @max_yaml_bytes 4 * 1024 * 1024
  @max_envelope_bytes div((@max_yaml_bytes + 64) * 4, 3)

  def max_yaml_bytes, do: @max_yaml_bytes
  def max_envelope_bytes, do: @max_envelope_bytes

  def decode_key(<<hex::binary-size(32)>>) do
    case Base.decode16(hex, case: :mixed) do
      {:ok, key} -> {:ok, key}
      :error -> {:error, :invalid_key}
    end
  end

  def decode_key(_), do: {:error, :invalid_key}

  def decrypt(envelope, key) do
    with {:ok, ciphertext, nonce, tag} <- split(envelope),
         {:ok, payload} <- authenticate(ciphertext, key, nonce, tag) do
      decode_string(payload)
    end
  end

  def encrypt(text, key) when byte_size(text) <= @max_yaml_bytes do
    # Rails's editor writes an ASCII-8BIT Ruby String. Serialize only that type.
    payload = IO.iodata_to_binary([<<4, 8, ?">>, dump_size(byte_size(text)), text])
    nonce = :crypto.strong_rand_bytes(@nonce_size)

    {ciphertext, tag} =
      :crypto.crypto_one_time_aead(:aes_128_gcm, key, nonce, payload, "", @tag_size, true)

    Enum.map_join([ciphertext, nonce, tag], "--", &Base.encode64/1)
  end

  defp split(envelope) when byte_size(envelope) <= @max_envelope_bytes do
    case :binary.split(trim_ascii(envelope), "--", [:global]) do
      [body, iv, auth] ->
        with {:ok, <<_first, _::binary>> = ciphertext} <- strict_base64(body),
             {:ok, <<nonce::binary-size(@nonce_size)>>} <- strict_base64(iv),
             {:ok, <<tag::binary-size(@tag_size)>>} <- strict_base64(auth) do
          {:ok, ciphertext, nonce, tag}
        else
          _ -> {:error, :invalid_message}
        end

      _ ->
        {:error, :invalid_message}
    end
  end

  defp split(_), do: {:error, :file_too_large}

  defp strict_base64(encoded) do
    with {:ok, decoded} <- Base.decode64(encoded), true <- Base.encode64(decoded) == encoded do
      {:ok, decoded}
    else
      _ -> :error
    end
  end

  def trim_ascii(bytes) do
    bytes = trim_left(bytes)
    binary_part(bytes, 0, end_offset(bytes, byte_size(bytes)))
  end

  defp trim_left(<<c, rest::binary>>) when c in [9, 10, 11, 12, 13, 32], do: trim_left(rest)
  defp trim_left(rest), do: rest

  defp end_offset(_, 0), do: 0

  defp end_offset(bytes, size) do
    if :binary.at(bytes, size - 1) in [9, 10, 11, 12, 13, 32],
      do: end_offset(bytes, size - 1),
      else: size
  end

  defp authenticate(ciphertext, key, nonce, tag) do
    case :crypto.crypto_one_time_aead(:aes_128_gcm, key, nonce, ciphertext, "", tag, false) do
      :error -> {:error, :authentication_failed}
      authenticated -> {:ok, authenticated}
    end
  end

  # Marshal 4.8: a bare String or a String with exactly one encoding flag (:E).
  # Do not interpret objects, symbols, references or arbitrary instance variables.
  defp decode_string(<<4, 8, ?", rest::binary>>), do: take_string(rest, :binary)
  defp decode_string(<<4, 8, ?I, ?", rest::binary>>), do: take_string(rest, :encoding_flag)
  defp decode_string(_), do: {:error, :unsupported_payload}

  defp take_string(input, encoding) do
    with {:ok, size, rest} when size <= @max_yaml_bytes <- load_size(input),
         <<text::binary-size(^size), ending::binary>> <- rest,
         true <- valid_ending?(ending, encoding) do
      {:ok, text}
    else
      _ -> {:error, :unsupported_payload}
    end
  end

  defp valid_ending?("", :binary), do: true
  defp valid_ending?(<<6, ?:, 6, ?E, flag>>, :encoding_flag) when flag in [?T, ?F], do: true
  defp valid_ending?(_, _), do: false

  defp load_size(<<0, rest::binary>>), do: {:ok, 0, rest}
  defp load_size(<<n, rest::binary>>) when n in 6..127, do: {:ok, n - 5, rest}

  defp load_size(<<width, bytes::binary-size(width), rest::binary>>) when width in 1..4 do
    size = :binary.decode_unsigned(bytes, :little)
    if dump_size(size) == <<width, bytes::binary>>, do: {:ok, size, rest}
  end

  defp load_size(_), do: :error

  defp dump_size(0), do: <<0>>
  defp dump_size(size) when size <= 122, do: <<size + 5>>

  defp dump_size(size) do
    bytes = :binary.encode_unsigned(size, :little)
    <<byte_size(bytes), bytes::binary>>
  end
end
