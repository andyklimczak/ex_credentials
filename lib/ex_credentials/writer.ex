defmodule ExCredentials.Writer do
  @moduledoc false

  alias ExCredentials.{RailsFormat, Source, Storage, YAML}

  @initial "# Encrypted credentials. Use string keys and YAML values.\n{}\n"

  def init(opts) do
    with {:ok, paths} <- Source.resolve(opts, :explicit),
         :ok <- distinct_paths(paths),
         :ok <- Storage.ensure_parent(paths.content_path) do
      Storage.with_lock(paths.content_path, fn ->
        with :ok <- Storage.assert_missing(paths.content_path) do
          case Source.key(paths.key_path) do
            {:ok, key} -> publish_initial(paths, key)
            {:error, :missing_key} -> create_pair(paths)
            {:error, _} = error -> error
          end
        end
      end)
    end
  end

  def edit(opts, editor) when is_function(editor, 1) do
    with {:ok, paths} <- Source.resolve(opts, :explicit),
         :ok <- distinct_paths(paths),
         {:ok, _} <- Storage.snapshot(paths.content_path) do
      Storage.with_lock(paths.content_path, fn -> edit_locked(paths, editor) end)
    end
  end

  defp distinct_paths(%{content_path: path, key_path: path}), do: {:error, :invalid_options}
  defp distinct_paths(_), do: :ok

  defp publish_initial(paths, key) do
    Storage.stage(paths.content_path, RailsFormat.encrypt(@initial, key), fn staged ->
      case Source.key(paths.key_path) do
        {:ok, ^key} -> Storage.publish_new(staged, paths.content_path)
        _ -> {:error, :changed_on_disk}
      end
    end)
  end

  defp create_pair(%{content_path: content_path, key_path: key_path}) do
    key = :crypto.strong_rand_bytes(16)
    key_text = Base.encode16(key, case: :lower) <> "\n"

    with :ok <- Storage.ensure_parent(key_path),
         :ok <- Storage.assert_missing(content_path),
         :ok <- Storage.assert_distinct_entries(content_path, key_path) do
      Storage.stage(content_path, RailsFormat.encrypt(@initial, key), fn staged_content ->
        Storage.stage(key_path, key_text, fn staged_key ->
          # Publish the key first. If the second publish fails or the process
          # is interrupted, keep the valid key; a retry can reuse it. Never
          # delete a key which another process could already have read.
          with :ok <- Storage.publish_new(staged_key, key_path) do
            case Storage.publish_new(staged_content, content_path) do
              :ok -> :ok
              {:error, _} -> {:error, :initialization_incomplete}
            end
          end
        end)
      end)
    end
  end

  defp edit_locked(paths, editor) do
    with {:ok, key} <- Source.key(paths.key_path),
         {:ok, {_, encrypted} = snapshot} <- Storage.snapshot(paths.content_path),
         {:ok, original} <- RailsFormat.decrypt(encrypted, key),
         {:ok, temp_dir} <- editor_directory() do
      Storage.with_private_directory(
        temp_dir,
        "ex-credentials-",
        fn dir ->
          editable = Path.join(dir, "credentials.yml")

          with :ok <- Storage.private_write(editable, original),
               :ok <- editor.(editable),
               {:ok, edited} <- read_edited(editable) do
            if edited == original do
              :unchanged
            else
              save_edit(paths, snapshot, key, edited)
            end
          end
        end,
        :temporary_file_failed
      )
    end
  end

  defp editor_directory do
    case System.tmp_dir() do
      nil -> {:error, :temporary_file_failed}
      dir -> {:ok, dir}
    end
  end

  defp read_edited(path) do
    with {:ok, %{type: :regular}} <- File.lstat(path),
         {:ok, bytes} <- Source.bounded_read(path, RailsFormat.max_yaml_bytes()) do
      {:ok, bytes}
    else
      {:error, :too_large} -> {:error, :file_too_large}
      _ -> {:error, :edited_file_unavailable}
    end
  end

  defp save_edit(paths, snapshot, key, edited) do
    with {:ok, _} <- YAML.parse(edited) do
      Storage.stage(paths.content_path, RailsFormat.encrypt(edited, key), fn staged ->
        with {:ok, ^key} <- Source.key(paths.key_path),
             :ok <- Storage.compare(paths.content_path, snapshot) do
          Storage.replace(staged, paths.content_path)
        else
          _ -> {:error, :changed_on_disk}
        end
      end)
    end
  end
end
