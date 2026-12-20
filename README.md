# ExCredentials

Encrypted YAML credentials for Elixir and Phoenix. Create credentials for a new project without Ruby, or use an existing Rails `credentials.yml.enc` and its key without conversion. Rails and Elixir can edit the same file in either direction. There is only one encrypted format: Rails credentials.

**Status:** 0.1.0 release candidate for owner review; not published on Hex. See the [verification checklist](https://github.com/andyklimczak/ex_credentials/blob/master/IMPLEMENTATION.md).

## Install

Install a C compiler, Make, `pkg-config`, libyaml development headers, and the Erlang/OTP headers (`erl_nif.h`). On Debian/Ubuntu, install `build-essential pkg-config libyaml-dev` and, if your OTP installation packages its headers separately, `erlang-dev` for the matching OTP version. ExCredentials uses libyaml, the syntax parser used by Ruby's Psych, without depending on Ruby. Linux is verified in CI. A macOS build path is provided for Xcode command line tools and `brew install libyaml pkg-config`, but is not verified in CI.

For candidate testing, add the Git dependency to `mix.exs` (pin `:ref` for a reproducible build):

```elixir
defp deps do
  [{:ex_credentials, git: "https://github.com/andyklimczak/ex_credentials.git", branch: "master"}]
end
```

Run `mix deps.get`. After a 0.1.0 publication, use `{:ex_credentials, "~> 0.1.0"}` instead. Phoenix and Ruby are not dependencies.

## Create or migrate credentials

- **New Elixir project:** Run `mix credentials.init`, then `EDITOR="code --wait" mix credentials.edit`. This starts with an empty YAML mapping and creates `config/master.key` only if no key is available. If the file already exists, `init` refuses to overwrite it.
- **Existing Rails project:** Copy `config/credentials.yml.enc` as-is and provide its matching key separately. For an environment-specific file, copy it to `config/credentials/<environment>.yml.enc` and select the environment in runtime settings or with `-e` in Mix. Do not run `init` or re-encrypt as part of migration.

Set `EX_CREDENTIALS_MASTER_KEY` using your deployment's secret injection; `RAILS_MASTER_KEY` is an equivalent source, including for existing Rails deployments. If both are nonblank they must match exactly. Blank variables are ignored. A nonblank variable takes precedence over any key file, even when incorrect. The key must be 32 hexadecimal characters, with no surrounding whitespace in an environment variable. A key file may have a trailing newline.

Never commit or ship a master key in a release image. Add `config/master.key` and `config/credentials/*.key` (plus any custom key locations) to your `.gitignore`. Use different keys for different environments.

## Read at runtime

```elixir
ExCredentials.fetch!([:mail, :token])       # value, or a redacted exception
ExCredentials.fetch([:mail, "token"])      # {:ok, value}, :error, or {:error, reason}
ExCredentials.get(["mail", "enabled"], true) # preserves false and nil
```

A path can be one string/atom or a nonempty list of string/atom keys. Only an absent path returns `:error` or the default; file, key, authentication and YAML errors are not treated as missing values. Each call reads the current file. `ExCredentials.load/1` reads once and returns a snapshot with string keys. `ExCredentials.read/1` returns the authenticated bytes without parsing; handle them as plaintext secrets.

```elixir
# config/config.exs — optional path settings, available during runtime config
import Config
config :ex_credentials, :credentials, environment: :production
```

Without an environment, default paths are `config/credentials.yml.enc` and `config/master.key`. With `:environment`, `config/credentials/<environment>.yml.enc` and `config/credentials/<environment>.key` each take precedence over the shared default independently. An invalid, unreadable or dangling environment-specific file is an error, not a reason to try the shared file. Use `:content_path` or `:key_path` to select an exact path. Relative paths use the process working directory, or the configured `:root`. Mix does not select an environment for you. Options to `load/1` and `read/1` override the application settings.

For a plain Elixir app:

```elixir
# config/runtime.exs
import Config
config :my_app, :mail_token, ExCredentials.fetch!([:mail, :token])
```

For a Phoenix app, add your endpoint configuration in the same file:

```elixir
config :my_app, MyAppWeb.Endpoint,
  secret_key_base: ExCredentials.fetch!(:secret_key_base)
```

Put path settings used by these lookups in `config/config.exs`, not earlier in the same `runtime.exs`: `config` declarations in a file are applied after the file finishes evaluation. If paths are only known at boot, call `ExCredentials.load/1` with explicit options inside `runtime.exs`. Values assigned to application configuration are not updated automatically on edit; restart the application or explicitly reload the credentials as appropriate.

## Mix commands

```sh
mix credentials.init -e development
VISUAL="code --wait" mix credentials.edit --environment development
mix credentials.validate -e development
mix credentials.show -e development
```

All four commands accept `--environment` (`-e`), `--root`, `--content-path` and `--key-path`. With an environment selected, `init` and `edit` target the environment-specific paths directly; `show` and `validate` perform the same fallback as runtime. `edit` requires an existing file; use `init` first if needed. `VISUAL` takes precedence over `EDITOR`. Use an editor that waits until the file is saved and closed. For paths with spaces, quote individual arguments in the editor command. Shell expansion is not performed. When `init` generates both files in the same directory, use distinct ASCII filenames made of letters, digits, dots, dashes and underscores; start and end with a non-dot character.

`validate` reports status, not values. **`show` writes plaintext**, even if redirected; never run it on application credentials in CI, recorded sessions, shared terminals, or bug reports. Mix can print build progress before the task on an uncompiled project; run `mix compile` first if you need a byte-exact stdout stream. Editing preserves the bytes saved by your editor, including comments and final newlines. An unchanged edit does not touch the original ciphertext. Nonzero editor exits and invalid YAML are not saved. CLI editing is supported on POSIX systems with a shell and a filesystem that supports hard links and atomic same-filesystem rename.

## Deploy an Elixir release

Build with `MIX_ENV=prod mix release` without credentials or keys. At runtime, mount or deploy the encrypted file under the release process's working directory (e.g. `/srv/my_app/config/credentials/production.yml.enc` when the working directory is `/srv/my_app`), or specify a `:root`/`:content_path`. Inject the key separately via `EX_CREDENTIALS_MASTER_KEY` or mount a restricted key file outside the release. The release can read credentials during `config/runtime.exs` before your app starts. Neither Ruby nor Mix is needed to run it. Install the libyaml shared library in the runtime image (for example, `libyaml-0-2` on Debian/Ubuntu); the compiler, headers and `pkg-config` are only needed to build.

Do not embed secrets in `config/config.exs`, BEAM files, images, command arguments or logs. Restrict access to the VM process, environment, runtime configuration and crash dumps. For details, see [Security](SECURITY.md).

## Supported data and troubleshooting

- Use one UTF-8 YAML mapping with unique string keys, including nested maps and lists. Booleans, null, finite decimal floats and integers are supported. Quote ambiguous literal strings (e.g. `"false"`, `"0012"`, or `"2026-01-30"`). Impossible calendar dates that Rails reads as strings remain strings. Malformed numeric spellings such as `.e+5`, or integer spellings interpreted differently across supported Psych versions such as `0x_`, must be quoted to use them literally. Plain multiline scalars that Psych reads as booleans or null are rejected; use a single-line keyword for the typed value, or a quoted or block scalar for literal multiline text. The Rails encrypted format is compatible, but parsing is limited to this YAML subset. Explicit tags other than `!!str`, aliases/anchors/merge keys, timestamp/date objects, non-finite or sexagesimal numbers, duplicate keys and additional documents are rejected by `load`/`validate`. Limits: 4 MiB of unencrypted YAML and 64 levels of collections.
- **Missing file/key:** Check the working directory, `--environment`, key file mount and the two key variables. An environment file and its key are selected independently on reads. If an existing environment-specific file uses the shared key, inject that key or pass `--key-path config/master.key` to `edit`.
- **Conflicting variables:** Unset one variable or supply the same key in both. An invalid environment key does not fall back to the key file.
- **Authentication failure:** Verify that the selected file belongs to the selected key and has not been corrupted. Do not run `init` to repair an existing file; restore a matching backup.
- **Editor canceled or failed:** The encrypted original is unchanged. If you were editing an environment-specific file that does not yet exist, initialize it explicitly instead of editing the shared file by mistake.

## Compatibility and development

The [CI matrix](https://github.com/andyklimczak/ex_credentials/blob/master/.github/workflows/ci.yml) verifies Elixir 1.19/1.20 on compatible OTP 27–29 pairs. The [verified baseline](https://github.com/andyklimczak/ex_credentials/actions/runs/50589657480) passed against ActiveSupport 7.0.10, 7.1.6, 7.2.4, 8.0.5.2 and 8.1.4.1, plus the full Rails 8.1.4.1 CLI. This is a credentials-format claim, not a claim that older Rails series are still maintained. Other versions are not verified.

With the build prerequisites above, Elixir, Hex, Ruby and Bundler installed, run `bash scripts/verify` for formatting, strict compile, tests, both directions of interoperability, release boot, documentation and a local package inspection. The Ruby reference reports its exact versions. All verification uses disposable generated data; never substitute application credentials. See [Contributing](CONTRIBUTING.md).

## License

[MIT](https://github.com/andyklimczak/ex_credentials/blob/master/LICENSE)
