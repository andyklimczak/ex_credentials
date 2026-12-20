# ExCredentials

[![CI](https://github.com/andyklimczak/ex_credentials/actions/workflows/ci.yml/badge.svg?branch=master)](https://github.com/andyklimczak/ex_credentials/actions/workflows/ci.yml?query=branch%3Amaster)

Encrypted YAML credentials for Elixir and Phoenix, using the Rails credentials format without a Ruby dependency.

## Install

ExCredentials is not yet on Hex. Add it to `deps` in `mix.exs` and run `mix deps.get`:

```elixir
{:ex_credentials, git: "https://github.com/andyklimczak/ex_credentials.git", branch: "master"}
```

Use Elixir 1.19 or 1.20 with compatible OTP. You need a C compiler, Make, `pkg-config`, libyaml headers, and the matching Erlang/OTP headers (`erl_nif.h`). On Debian/Ubuntu, install `build-essential pkg-config libyaml-dev` and, if OTP packages its headers separately, `erlang-dev`. Linux is tested in CI; macOS is not verified.

## Quick start

First add `config/master.key` and `config/credentials/*.key` to your `.gitignore`. Then run:

```sh
mix credentials.init
VISUAL="code --wait" mix credentials.edit
```

Use an editor that waits until you close the file. Save a mapping such as:

```yaml
mail:
  enabled: false
  region: local
```

Read it in `iex -S mix` or in `config/runtime.exs`:

```elixir
ExCredentials.fetch!([:mail, :region])       # "local"
ExCredentials.get(["mail", "enabled"], true) # false
ExCredentials.get(:missing)                 # nil

snapshot = ExCredentials.load!()            # one read, string keys
Map.fetch(snapshot, "mail")                 # {:ok, %{"enabled" => false, "region" => "local"}}
```

Lookups read the latest file. Defaults apply only to missing paths, not to `false`, YAML `null` or load failures. Use `ExCredentials.fetch/1` to tell `:error` (missing) from `{:ok, nil}` (null) and `{:error, reason}` (failure).

## Rails and deployment

Copy Rails' `config/credentials.yml.enc` as-is and supply its matching key separately. Skip `init`: Rails can reopen files edited with Mix, and Elixir can read Rails edits. Use a single YAML mapping with unique string keys and plain data; see the [configuration and deployment guide](guides/usage.md) for the supported subset and environment-specific paths.

Supply the key via `EX_CREDENTIALS_MASTER_KEY`, `RAILS_MASTER_KEY`, or `config/master.key`. Both variables take precedence over the file; if both are nonblank, they must match. Never commit the key or include it in a release image. At runtime, place the encrypted file under the release working directory or configure a path; install the libyaml shared library (e.g. `libyaml-0-2` on Debian/Ubuntu). Ruby, Mix and build tools are not needed to run the release.

| Mix command | What it does |
| --- | --- |
| `mix credentials.init` | Create encrypted credentials without overwriting an existing file. |
| `mix credentials.edit` | Edit and validate before saving. |
| `mix credentials.validate` | Check credentials without printing values. |
| `mix credentials.show` | **Print plaintext**; use with care. |

Run `mix help credentials.edit` for editor and path options. See the [API reference source](https://github.com/andyklimczak/ex_credentials/blob/master/lib/ex_credentials.ex), [Security](SECURITY.md), [Contributing](CONTRIBUTING.md), and [MIT license](https://github.com/andyklimczak/ex_credentials/blob/master/LICENSE).
