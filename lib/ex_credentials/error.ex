defmodule ExCredentials.Error do
  @moduledoc """
  A redacted credentials error. `reason` is a stable atom; the message does
  not include paths, keys, credentials, YAML fragments or editor output.
  """

  defexception [:reason]

  @type t :: %__MODULE__{reason: atom()}

  @impl true
  def message(%__MODULE__{reason: :missing_credential}), do: "credential path was not found"
  def message(%__MODULE__{reason: :missing_file}), do: "encrypted credentials file was not found"

  def message(%__MODULE__{reason: :file_unreadable}),
    do: "encrypted credentials file could not be read"

  def message(%__MODULE__{reason: :file_too_large}),
    do: "credentials exceed the supported size limit"

  def message(%__MODULE__{reason: :missing_key}),
    do: "provide a master key via EX_CREDENTIALS_MASTER_KEY, RAILS_MASTER_KEY or the key file"

  def message(%__MODULE__{reason: :key_unreadable}), do: "master key file could not be read"

  def message(%__MODULE__{reason: :invalid_key}),
    do: "master key must be exactly 32 hexadecimal characters"

  def message(%__MODULE__{reason: :conflicting_key_sources}),
    do:
      "EX_CREDENTIALS_MASTER_KEY and RAILS_MASTER_KEY are both set and disagree; unset one or make them match"

  def message(%__MODULE__{reason: :authentication_failed}),
    do: "credentials could not be authenticated; check the key and encrypted file"

  def message(%__MODULE__{reason: :invalid_message}),
    do: "not a valid Rails encrypted credentials file"

  def message(%__MODULE__{reason: :unsupported_payload}),
    do: "authenticated Rails payload is not a supported serialized string"

  def message(%__MODULE__{reason: :invalid_yaml}), do: "credentials must contain valid UTF-8 YAML"

  def message(%__MODULE__{reason: :unsupported_yaml}),
    do: "unsupported YAML; use one mapping with unique string keys and plain data values"

  def message(%__MODULE__{reason: :invalid_options}),
    do: "invalid credentials options; check paths and environment name"

  def message(%__MODULE__{}), do: "credentials operation failed"
end
