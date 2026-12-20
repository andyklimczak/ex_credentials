defmodule ExCredentials.RuntimeTest do
  use ExUnit.Case, async: false

  alias ExCredentials.{Error, RailsFormat}

  @vars ["EX_CREDENTIALS_MASTER_KEY", "RAILS_MASTER_KEY"]
  @text "# synthetic\nmail: {enabled: false, address: null}\nregion: common\n"

  setup do
    previous = Enum.map(@vars, &{&1, System.get_env(&1)})
    Enum.each(@vars, &System.delete_env/1)
    saved = Application.fetch_env(:ex_credentials, :credentials)

    root = Path.join(System.tmp_dir!(), "ex-credentials-test-#{unique()}")
    File.mkdir!(root)
    File.chmod!(root, 0o700)
    File.mkdir_p!(Path.join(root, "config/credentials"))
    Application.put_env(:ex_credentials, :credentials, root: root)

    on_exit(fn ->
      Enum.each(previous, fn
        {name, nil} -> System.delete_env(name)
        {name, value} -> System.put_env(name, value)
      end)

      case saved do
        :error -> Application.delete_env(:ex_credentials, :credentials)
        {:ok, value} -> Application.put_env(:ex_credentials, :credentials, value)
      end

      File.rm_rf!(root)
    end)

    key = :crypto.strong_rand_bytes(16)
    hex = Base.encode16(key, case: :lower)
    file = Path.join(root, "config/credentials.yml.enc")
    key_file = Path.join(root, "config/master.key")
    File.write!(file, RailsFormat.encrypt(@text, key))
    File.write!(key_file, hex <> "\n")
    File.chmod!(key_file, 0o600)

    %{root: root, key: key, hex: hex, encrypted_path: file, key_file: key_file}
  end

  test "fetch, fetch! and get distinguish missing, false, null and loading errors", ctx do
    assert_result(ExCredentials.fetch([:mail, "enabled"]), {:ok, false})
    assert_result(ExCredentials.fetch!(["mail", :address]), nil)
    assert_result(ExCredentials.get([:mail, "address"], :fallback), nil)
    assert_result(ExCredentials.get([:mail, "enabled"], true), false)
    assert_result(ExCredentials.get([:mail, "absent"], :fallback), :fallback)
    assert_result(ExCredentials.fetch(:absent), :error)
    assert_raise Error, "credential path was not found", fn -> ExCredentials.fetch!("absent") end

    File.rm!(ctx.encrypted_path)
    assert ExCredentials.fetch(:region) == {:error, :missing_file}

    assert_raise Error, "encrypted credentials file was not found", fn ->
      ExCredentials.get(:region, :fallback)
    end
  end

  test "get/1 defaults to nil only for missing paths, not for load failures", ctx do
    assert_result(ExCredentials.get(:region), "common")
    assert_result(ExCredentials.get([:mail, "enabled"]), false)
    assert_result(ExCredentials.get([:mail, :absent]), nil)
    assert_result(ExCredentials.get([:mail, :address]), nil)
    assert_result(ExCredentials.fetch([:mail, :address]), {:ok, nil})

    File.rm!(ctx.key_file)
    error = assert_raise Error, fn -> ExCredentials.get(:absent) end
    assert error.reason == :missing_key
  end

  test "configuration is explicit, and calls reload while prior maps remain snapshots", ctx do
    data = ExCredentials.load!()
    assert_result(get_in(data, ["mail", "enabled"]), false)

    File.write!(ctx.encrypted_path, RailsFormat.encrypt("region: changed\n", ctx.key))
    assert_result(data["region"], "common")
    assert_result(ExCredentials.fetch!(:region), "changed")

    File.rename!(ctx.encrypted_path, Path.join(ctx.root, "custom.enc"))
    File.rename!(ctx.key_file, Path.join(ctx.root, "custom.key"))

    assert_result(
      ExCredentials.read(content_path: "custom.enc", key_path: "custom.key"),
      {:ok, "region: changed\n"}
    )

    assert ExCredentials.load(environment: "../staging") == {:error, :invalid_options}
    assert ExCredentials.load(key_path: <<0>>) == {:error, :invalid_options}
    assert ExCredentials.load(unknown: true) == {:error, :invalid_options}
  end

  test "chooses environment paths independently and never falls back after failure", ctx do
    env_file = Path.join(ctx.root, "config/credentials/staging.yml.enc")
    env_key = Path.join(ctx.root, "config/credentials/staging.key")
    given = [environment: "staging"]
    assert_result(ExCredentials.load(given), ExCredentials.load())

    File.write!(env_file, RailsFormat.encrypt("region: staging\n", ctx.key))
    assert_result(ExCredentials.load(given), {:ok, %{"region" => "staging"}})
    assert_result(ExCredentials.load!(given), %{"region" => "staging"})

    wrong = :crypto.strong_rand_bytes(16)
    File.write!(env_key, Base.encode16(wrong))
    assert ExCredentials.load(given) == {:error, :authentication_failed}
    error = assert_raise Error, fn -> ExCredentials.load!(given) end
    assert error.reason == :authentication_failed

    File.rm!(env_file)
    assert ExCredentials.load(given) == {:error, :authentication_failed}
    File.write!(env_file, RailsFormat.encrypt("region: staging\n", wrong))
    assert_result(ExCredentials.load(given), {:ok, %{"region" => "staging"}})
    File.write!(env_file, "not credentials")
    assert ExCredentials.load(given) == {:error, :invalid_message}

    assert_result(
      ExCredentials.load(given ++ [content_path: ctx.encrypted_path, key_path: ctx.key_file]),
      ExCredentials.load()
    )
  end

  test "a dangling environment-specific symlink is not treated as an absent override", ctx do
    link = Path.join(ctx.root, "config/credentials/staging.yml.enc")
    File.ln_s!(Path.join(ctx.root, "absent.enc"), link)
    assert ExCredentials.load(environment: :staging) == {:error, :missing_file}
  end

  for variable <- @vars do
    test "#{variable} works independently and takes precedence over a key file", ctx do
      File.write!(ctx.key_file, "not a key")
      System.put_env(unquote(variable), ctx.hex)
      assert_result(ExCredentials.fetch!(:region), "common")
      File.rm!(ctx.key_file)
      assert_result(ExCredentials.fetch!(:region), "common")

      System.put_env(unquote(variable), "G" <> String.duplicate("0", 31))
      File.write!(ctx.key_file, ctx.hex)
      assert ExCredentials.load() == {:error, :invalid_key}
    end
  end

  test "matching environment variables are accepted; conflicting values are redacted", ctx do
    Enum.each(@vars, &System.put_env(&1, ctx.hex))
    assert_result(ExCredentials.fetch!(:region), "common")
    other = :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
    System.put_env("RAILS_MASTER_KEY", other)
    assert ExCredentials.fetch(:region) == {:error, :conflicting_key_sources}

    error = assert_raise Error, fn -> ExCredentials.fetch!(:region) end
    message = Exception.message(error)

    assert_result(
      String.contains?(message, "EX_CREDENTIALS_MASTER_KEY and RAILS_MASTER_KEY"),
      true
    )

    assert_result(String.contains?(message, "disagree"), true)
    leaked? = String.contains?(message, [ctx.hex, other])
    refute leaked?, "error must not expose either key"
  end

  test "missing and blank sources fall back to the key file, not the reverse", ctx do
    assert_result(ExCredentials.fetch!(:region), "common")
    System.put_env("EX_CREDENTIALS_MASTER_KEY", " \t\n")
    System.put_env("RAILS_MASTER_KEY", "")
    assert_result(ExCredentials.fetch!(:region), "common")
    File.rm!(ctx.key_file)
    assert ExCredentials.load() == {:error, :missing_key}
    System.put_env("RAILS_MASTER_KEY", ctx.hex)
    assert_result(ExCredentials.fetch!(:region), "common")
    System.put_env("RAILS_MASTER_KEY", "")
    System.put_env("EX_CREDENTIALS_MASTER_KEY", ctx.hex)
    assert_result(ExCredentials.fetch!(:region), "common")
  end

  test "malformed nested lookups are rejected before accessing credentials", ctx do
    value = "synthetic-#{unique()}"
    File.write!(ctx.encrypted_path, RailsFormat.encrypt("prefix: {secret: #{value}}", ctx.key))
    invalid = [:prefix | "improper tail"]
    assert ExCredentials.fetch(invalid) == {:error, :invalid_lookup_path}
    assert ExCredentials.fetch([:prefix, %{}]) == {:error, :invalid_lookup_path}

    error = assert_raise Error, fn -> ExCredentials.fetch!(invalid) end
    formatted = Exception.format(:error, error, [])
    leaked? = String.contains?(formatted, [value, "improper tail"])
    refute leaked?, "invalid paths must not expose path content or credentials"
  end

  test "malformed credentials and absent paths never appear in error text", ctx do
    marker = "synthetic-#{unique()}"
    File.write!(ctx.encrypted_path, RailsFormat.encrypt("#{marker}: [broken", ctx.key))

    for read <- [fn -> ExCredentials.fetch!(marker) end, &ExCredentials.load!/0] do
      err = assert_raise Error, read
      assert err.reason == :invalid_yaml
      leaked_yaml? = String.contains?(Exception.message(err), marker)
      refute leaked_yaml?, "error must not expose YAML"
    end

    File.write!(ctx.encrypted_path, RailsFormat.encrypt("ok: true", ctx.key))
    err = assert_raise Error, fn -> ExCredentials.fetch!(marker) end
    leaked_path? = String.contains?(Exception.message(err), marker)
    refute leaked_path?, "error must not expose lookup input"
  end

  test "refuses YAML aliases, custom tags, and collections beyond the depth limit", ctx do
    for text <- [
          "a: &x 1\nb: *x\n",
          "a: &x []\n",
          "a: ! scalar\n",
          "a: !\n",
          "a: [!]\n",
          "a: ! \"scalar\"\n",
          "a: ! []\n",
          "a: !custom scalar\n",
          "a: " <> String.duplicate("[", 64) <> "0" <> String.duplicate("]", 64)
        ] do
      File.write!(ctx.encrypted_path, RailsFormat.encrypt(text, ctx.key))
      assert_result(ExCredentials.load(), {:error, :unsupported_yaml})
    end
  end

  test "the token parser does not start or consult the yamerl constructor application", ctx do
    previous = Application.fetch_env(:yamerl, :node_mods)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:yamerl, :node_mods, value)
        :error -> Application.delete_env(:yamerl, :node_mods)
      end
    end)

    Application.put_env(:yamerl, :node_mods, :invalid_constructor_configuration)
    refute Enum.any?(Application.started_applications(), &(elem(&1, 0) == :yamerl))
    File.write!(ctx.encrypted_path, RailsFormat.encrypt("flag: !!str false\n", ctx.key))
    assert_result(ExCredentials.load(), {:ok, %{"flag" => "false"}})
  end

  test "enforces depth, byte and token budgets without returning credential text", ctx do
    # Cross feed boundaries as well as exercising exact accepted depth.
    nest = fn levels ->
      "a: " <>
        String.duplicate("[", levels) <>
        "\"" <>
        String.duplicate("q", 20_000) <>
        "\"" <> String.duplicate("]", levels)
    end

    File.write!(ctx.encrypted_path, RailsFormat.encrypt(nest.(63), ctx.key))
    assert_result(match?({:ok, %{"a" => [_]}}, ExCredentials.load()), true)
    File.write!(ctx.encrypted_path, RailsFormat.encrypt(nest.(64), ctx.key))
    assert_result(ExCredentials.load(), {:error, :unsupported_yaml})

    # This map/sequence emits eleven structural tokens, two per scalar
    # entry, and three for the final empty sequence: exactly 100,000.
    dense = "a:\n" <> String.duplicate("  - 0\n", 49_993)
    File.write!(ctx.encrypted_path, RailsFormat.encrypt(dense <> "  - []\n", ctx.key))

    assert_result(
      match?({:ok, %{"a" => items}} when length(items) == 49_994, ExCredentials.load()),
      true
    )

    File.write!(ctx.encrypted_path, RailsFormat.encrypt(dense <> "  - 0\n  - 0\n", ctx.key))
    assert_result(ExCredentials.load(), {:error, :yaml_complexity_limit})

    max_bytes = RailsFormat.max_yaml_bytes()
    comment = "#" <> String.duplicate(" ", max_bytes - 1)
    assert_result(ExCredentials.YAML.parse(comment), {:ok, %{}})
    assert_result(ExCredentials.YAML.parse(comment <> " "), {:error, :file_too_large})
  end

  test "mapping separator checks do not index every line" do
    prefix = String.duplicate("\n", 3_000_000)
    assert_result(ExCredentials.YAML.parse(prefix <> ~s(a: "{b:}")), {:ok, %{"a" => "{b:}"}})
    assert_result(ExCredentials.YAML.parse(prefix <> "a: {b:}"), {:error, :invalid_yaml})
  end

  defp assert_result(actual, expected) do
    equal? = actual === expected
    assert equal?, "credential result differs from expected"
  end

  defp unique, do: Base.url_encode64(:crypto.strong_rand_bytes(12), padding: false)
end
