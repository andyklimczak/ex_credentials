defmodule ExCredentials.StorageTest do
  use ExUnit.Case, async: true

  alias ExCredentials.Storage

  setup do
    name =
      "ex-credentials-storage-" <>
        Base.url_encode64(:crypto.strong_rand_bytes(12), padding: false)

    root = Path.join(System.tmp_dir!(), name)
    File.mkdir!(root)
    File.chmod!(root, 0o700)
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root, target: Path.join(root, "target.enc")}
  end

  test "exception before publish leaves existing ciphertext and no staging files", ctx do
    original = :crypto.strong_rand_bytes(80)
    File.write!(ctx.target, original)

    assert_raise RuntimeError, "synthetic interruption", fn ->
      Storage.with_lock(ctx.target, fn ->
        Storage.stage(ctx.target, :crypto.strong_rand_bytes(80), fn _ ->
          raise "synthetic interruption"
        end)
      end)
    end

    same? = File.read!(ctx.target) == original
    assert same?, "interruption changed the original ciphertext"
    assert File.ls!(ctx.root) == ["target.enc"]
  end

  test "lock cleanup failure is reported without deleting an unexpected entry", ctx do
    marker = Path.join(ctx.target <> ".lock", "synthetic")

    assert Storage.with_lock(ctx.target, fn -> File.touch!(marker) end) ==
             {:error, :lock_cleanup_failed}

    assert File.exists?(marker)
  end

  test "a destination created during staging is never overwritten", ctx do
    different = :crypto.strong_rand_bytes(80)

    assert {:error, :already_exists} =
             Storage.stage(ctx.target, :crypto.strong_rand_bytes(80), fn staged ->
               File.write!(ctx.target, different, [:exclusive])
               Storage.publish_new(staged, ctx.target)
             end)

    same? = File.read!(ctx.target) == different
    assert same?, "the existing ciphertext was overwritten"
    assert File.ls!(ctx.root) == ["target.enc"]
  end

  test "symlink destination is refused for writes", ctx do
    linked = Path.join(ctx.root, "referent")
    File.write!(linked, :crypto.strong_rand_bytes(80))
    File.ln_s!(linked, ctx.target)
    assert Storage.snapshot(ctx.target) == {:error, :unsafe_path}
    assert Storage.assert_missing(ctx.target) == {:error, :already_exists}
  end
end
