# ExCredentials

[![CI](https://github.com/andyklimczak/ex_credentials/actions/workflows/ci.yml/badge.svg?branch=master)](https://github.com/andyklimczak/ex_credentials/actions/workflows/ci.yml?query=branch%3Amaster)
[![Hex version](https://img.shields.io/hexpm/v/ex_credentials)](https://hex.pm/packages/ex_credentials)
[![HexDocs](https://img.shields.io/badge/docs-HexDocs-blue)](https://hexdocs.pm/ex_credentials/)
[![MIT license](https://img.shields.io/badge/license-MIT-green)](https://github.com/andyklimczak/ex_credentials/blob/v0.1.1/LICENSE)

Encrypted credentials for Elixir and Phoenix. Commit the encrypted YAML file to Git and keep the master key separate: inject it at runtime or store it in a private key file.

Already have Rails credentials? ExCredentials can read the encrypted file as-is, without conversion or Ruby.

## Install

Add ExCredentials to `deps` in `mix.exs`:

```elixir
{:ex_credentials, "~> 0.1.1"}
```

Then run `mix deps.get`.

Use Elixir 1.19 or 1.20 with compatible OTP. The library uses OTP crypto and a pure Erlang YAML parser; no native build tools are needed.

## Quick start

First add `config/master.key` and `config/credentials/*.key` to your `.gitignore`. Then run:

```sh
mix credentials.init
VISUAL="code --wait" mix credentials.edit
```

Use an editor that waits until you close the file. Replace the `{}` line with your credentials, for example:

```yaml
example_service:
  api_key: "fake-api-key-not-a-secret"
```

Load the key at boot in `config/runtime.exs` (replace `:my_app` with your app name):

```elixir
import Config
config :my_app, :example_api_key, ExCredentials.fetch!([:example_service, :api_key])
```

Use one YAML mapping with unique string keys. Quote ambiguous strings and use `|` for multiline strings. Validation rejects unsupported constructs.

## Rails and deployment

For an existing Rails file, skip `init`: copy `config/credentials.yml.enc` as-is, supply its matching key separately, and run `mix credentials.validate`. Not all YAML accepted by Rails is supported.

At boot, supply the master key via `EX_CREDENTIALS_MASTER_KEY`, `RAILS_MASTER_KEY`, or a separate private `config/master.key` file. A compiled release needs neither Ruby nor Mix. The Mix write commands have [Unix-like prerequisites](guides/usage.md#edit-and-validate) and are tested on Linux. See the [usage guide](guides/usage.md) for Phoenix setup, snapshots, and deployment.

| Mix command | What it does |
| --- | --- |
| `mix credentials.init` | Create encrypted credentials without overwriting an existing file. |
| `mix credentials.edit` | Edit and validate before saving. |
| `mix credentials.validate` | Check credentials without printing values. |
| `mix credentials.show` | **Print plaintext**; use with care. |

Run `mix help credentials.edit` for editor and path options. See the [ExCredentials API](https://hexdocs.pm/ex_credentials/ExCredentials.html), [Security](SECURITY.md), [Contributing](CONTRIBUTING.md), and [MIT license](https://github.com/andyklimczak/ex_credentials/blob/master/LICENSE).
