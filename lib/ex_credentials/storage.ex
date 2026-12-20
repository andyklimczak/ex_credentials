defmodule ExCredentials.Storage do
  @moduledoc false

  alias ExCredentials.Source

  def with_lock(path, fun) do
    lock = path <> ".lock"

    case File.mkdir(lock) do
      :ok ->
        try do
          fun.()
        after
          File.rmdir(lock)
        end

      {:error, :eexist} ->
        {:error, :locked}

      {:error, _} ->
        {:error, :write_failed}
    end
  end

  def ensure_parent(path), do: write_result(File.mkdir_p(Path.dirname(path)))

  def assert_missing(path) do
    case File.lstat(path) do
      {:error, :enoent} -> :ok
      {:ok, _} -> {:error, :already_exists}
      {:error, _} -> {:error, :write_failed}
    end
  end

  def snapshot(path) do
    with {:ok, before} <- regular_stat(path),
         {:ok, data} <- Source.ciphertext(path),
         {:ok, after_read} <- regular_stat(path),
         true <- before == after_read do
      {:ok, {before, data}}
    else
      false -> {:error, :changed_on_disk}
      error -> error
    end
  end

  def compare(path, expected) do
    case snapshot(path) do
      {:ok, ^expected} -> :ok
      _ -> {:error, :changed_on_disk}
    end
  end

  defp regular_stat(path) do
    case File.lstat(path, time: :posix) do
      {:ok, %{type: :regular} = stat} -> {:ok, Map.from_struct(stat) |> Map.delete(:atime)}
      {:ok, _} -> {:error, :unsafe_path}
      {:error, :enoent} -> {:error, :missing_file}
      {:error, _} -> {:error, :file_unreadable}
    end
  end

  def stage(path, bytes, fun) do
    with_private_directory(
      Path.dirname(path),
      ".ex-credentials-",
      fn dir ->
        staged = Path.join(dir, "staged")
        with :ok <- private_write(staged, bytes), do: fun.(staged)
      end,
      :write_failed
    )
  end

  def with_private_directory(parent, prefix, fun, reason) do
    name = prefix <> Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)
    dir = Path.join(parent, name)

    case File.mkdir(dir) do
      :ok ->
        try do
          case File.chmod(dir, 0o700) do
            :ok -> fun.(dir)
            {:error, _} -> {:error, reason}
          end
        after
          # If cleanup fails, do not report the operation as successful.
          case File.rm_rf(dir) do
            {:ok, _} -> :ok
            {:error, _, _} -> throw({__MODULE__, :cleanup_failed})
          end
        end

      {:error, _} ->
        {:error, reason}
    end
  catch
    :throw, {__MODULE__, :cleanup_failed} -> {:error, :cleanup_failed}
  end

  def private_write(path, bytes) do
    with {:ok, file} <- :file.open(path, [:write, :binary, :raw, :exclusive]) do
      result =
        try do
          with :ok <- File.chmod(path, 0o600),
               :ok <- :file.write(file, bytes) do
            :file.sync(file)
          end
        after
          # :file.sync/1 already reports delayed write failures.
          :file.close(file)
        end

      write_result(result)
    else
      {:error, _} -> {:error, :write_failed}
    end
  end

  # Hard-link publication is atomic and never overwrites an existing path.
  def publish_new(staged, destination) do
    case File.ln(staged, destination) do
      :ok -> :ok
      {:error, :eexist} -> {:error, :already_exists}
      {:error, _} -> {:error, :write_failed}
    end
  end

  # Both paths are on the same filesystem (stash is under the target directory).
  def replace(staged, destination), do: write_result(File.rename(staged, destination))

  defp write_result(:ok), do: :ok
  defp write_result({:error, _}), do: {:error, :write_failed}
end
