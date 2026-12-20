# ExCredentials

Use the same encrypted credentials file in Rails and Elixir. No export step, new file format, or Ruby runtime in your Elixir application.

**Status: initial scaffold. Not published or ready for application secrets.** The examples below show the intended API, not functionality available in this commit. See the [implementation checklist](IMPLEMENTATION.md).

## The intended workflow

1. Copy `config/credentials.yml.enc` to the same path in your Elixir project.
2. Provide its matching `config/master.key` locally or set `RAILS_MASTER_KEY`. Keep the key out of Git and release artifacts. Use separate keys for development and production.
3. Read configuration at runtime:

```elixir
# config/runtime.exs
import Config

config :my_app, MyAppWeb.Endpoint,
  secret_key_base: ExCredentials.fetch!(:secret_key_base)

config :my_app, :mail_token, ExCredentials.fetch!([:mail, :token])
```

```elixir
ExCredentials.fetch([:mail, :token])        # {:ok, value} or :error
ExCredentials.get(["mail", "enabled"], true) # preserves false if configured
```

The same workflow should work in a plain Mix project. Phoenix is optional.

## Intended commands

```sh
mix credentials.init                   # new projects only
EDITOR="code --wait" mix credentials.edit
mix credentials.edit --environment development
mix credentials.validate               # check without printing values
mix credentials.show                   # intentionally prints plaintext
```

Do not run `show` in CI, shared terminals, session recordings or bug reports. Editing should preserve comments, formatting and unchanged bytes. A file saved in Elixir must remain readable and editable by Rails.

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
