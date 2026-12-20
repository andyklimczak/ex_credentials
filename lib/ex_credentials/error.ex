defmodule ExCredentials.Error do
  @moduledoc """
  A redacted credentials error. `reason` is a stable atom; the message does
  not include paths, keys, credentials, YAML fragments or editor output.
  """

  defexception [:reason]

  @type t :: %__MODULE__{reason: atom()}

  @impl true
  def message(%__MODULE__{reason: :missing_credential}), do: "credential path was not found"

  def message(%__MODULE__{reason: :invalid_lookup_path}),
    do: "credential path must be a string, atom or nonempty list of keys"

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

  def message(%__MODULE__{reason: :yaml_parser_unavailable}),
    do:
      "could not load the credentials YAML parser; check that the libyaml runtime library is installed"

  def message(%__MODULE__{reason: :invalid_options}),
    do: "invalid credentials options; check paths and environment name"

  def message(%__MODULE__{reason: :already_exists}),
    do: "credentials or key file already exists; no file was overwritten"

  def message(%__MODULE__{reason: :overlapping_paths}),
    do: "encrypted credentials and the master key must have distinct destinations"

  def message(%__MODULE__{reason: :unsafe_destination_name}),
    do:
      "use portable ASCII filenames when creating the master key and credentials in the same directory"

  def message(%__MODULE__{reason: :locked}),
    do: "another credentials operation holds the file lock"

  def message(%__MODULE__{reason: :unsafe_path}),
    do: "encrypted credentials must be a regular file, not a symlink"

  def message(%__MODULE__{reason: :write_failed}),
    do: "credentials could not be written; check destination permissions"

  def message(%__MODULE__{reason: :initialization_incomplete}),
    do:
      "the key was saved but the encrypted file was not; keep the key and check the destination before retrying"

  def message(%__MODULE__{reason: :changed_on_disk}),
    do: "credentials or their key changed on disk; no edit was saved"

  def message(%__MODULE__{reason: :editor_unavailable}),
    do: "set VISUAL or EDITOR to a blocking editor command, such as code --wait"

  def message(%__MODULE__{reason: :editor_failed}),
    do: "editor did not finish successfully; no edit was saved"

  def message(%__MODULE__{reason: :unsafe_temporary_directory}),
    do: "use a trusted private or sticky temporary directory for credentials editing"

  def message(%__MODULE__{reason: :temporary_file_failed}),
    do: "could not create a private editor directory"

  def message(%__MODULE__{reason: :edited_file_unavailable}),
    do: "the edited file is unavailable or is not a regular file"

  def message(%__MODULE__{reason: :cleanup_failed}),
    do:
      "could not clean up a private working directory; check the operation and remove temporary files safely"

  def message(%__MODULE__{reason: :lock_cleanup_failed}),
    do: "could not remove the credentials lock; the operation may have saved changes"

  def message(%__MODULE__{reason: :startup_failed}),
    do: "could not start ExCredentials dependencies"

  def message(%__MODULE__{}), do: "credentials operation failed"
end
