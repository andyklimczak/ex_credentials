# ExCredentials

Store encrypted YAML credentials for any Elixir or Phoenix application. ExCredentials uses the Rails credentials format as its only format. You don't need Rails or Ruby; if you already use Rails, you can reuse its credentials directly.

**Status: in development and not published.** See the [implementation checklist](IMPLEMENTATION.md) for verification and remaining release checks.

## Read credentials at runtime

1. Run `mix credentials.init` in a new project, or copy your existing Rails `config/credentials.yml.enc` to the same path without re-encrypting it.
2. Provide its matching `config/master.key` locally or set `EX_CREDENTIALS_MASTER_KEY`. `RAILS_MASTER_KEY` is an equivalent source for existing Rails setups. If both variables are nonblank they must match; otherwise loading fails without revealing either value. Environment variables take precedence over the key file. Keep keys out of Git and release artifacts. Use separate keys for development and production.
3. Read configuration at runtime:

```elixir
# config/runtime.exs
import Config

config :my_app, MyAppWeb.Endpoint,
  secret_key_base: ExCredentials.fetch!(:secret_key_base)

config :my_app, :mail_token, ExCredentials.fetch!([:mail, :token])
```

```elixir
ExCredentials.fetch([:mail, :token])        # {:ok, value}, :error (missing), or {:error, reason}
ExCredentials.get(["mail", "enabled"], true) # preserves false if configured
```

Phoenix is optional. Each call reads the current file; `ExCredentials.load/1` returns a snapshot with string keys. Values assigned into application configuration remain fixed until that configuration is reloaded.

For lookups in `config/runtime.exs`, set path options in `config/config.exs`, or pass them directly to `load/1` in the runtime file. A `config` declaration in `runtime.exs` is not applied until that file finishes evaluating. Relative paths are based on `:root` (the working directory by default), not the Mix environment. With `:environment` selected, `config/credentials/<environment>.yml.enc` and the matching `.key` each take precedence over their shared defaults when present. An invalid file, invalid key or dangling symlink does not trigger fallback. Override either choice explicitly with `:content_path` or `:key_path`.

## Mix commands

```sh
mix credentials.init                   # new projects only
EDITOR="code --wait" mix credentials.edit
mix credentials.edit --environment development
mix credentials.validate               # check without printing values
mix credentials.show                   # intentionally prints plaintext
```

Do not run `show` in CI, shared terminals, session recordings or bug reports. `edit` requires an existing file and a blocking editor. An unsuccessful editor or invalid YAML leaves the encrypted original unchanged; a no-op leaves the ciphertext untouched. Comments, formatting and line endings are preserved as saved by the editor. The `--root`, `--content-path` and `--key-path` options work with all four commands. With `--environment` (or `-e`), `init` and `edit` target the environment-specific paths; `show` and `validate` use the same fallback rules as runtime reads.

## Development

Run the Elixir checks from the repository root:

```sh
mix format --check-formatted
MIX_ENV=test mix compile --warnings-as-errors
mix test --warnings-as-errors
```

Ruby is used only as an independent compatibility reference. To exercise the disposable ActiveSupport fixture:

```sh
export BUNDLE_GEMFILE="$PWD/test/interop/Gemfile"
export BUNDLE_PATH="$PWD/vendor/bundle"
bundle install
bundle exec ruby test/interop/rails_fixture.rb
```

The fixture generates a fresh key in a temporary directory and cleans up after itself. This smoke test checks Rails against itself, **not** Elixir compatibility. Never submit an application's credential files, keys or decrypted output as examples or fixtures.

## License

[MIT](LICENSE)
