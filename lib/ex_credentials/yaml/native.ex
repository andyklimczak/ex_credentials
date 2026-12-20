defmodule ExCredentials.YAML.Native do
  @moduledoc false
  @on_load :load_nif

  def load_nif do
    path = :filename.join(:code.priv_dir(:ex_credentials), ~c"ex_credentials_yaml")
    :erlang.load_nif(path, 0)
  end

  def events(_bytes), do: :erlang.nif_error(:not_loaded)
end
