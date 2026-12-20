# Changelog

## 0.1.1

First tagged version for Git installation.

- Parse YAML with pure Erlang yamerl tokens; no native parser or system development packages are needed.
- Read, validate, create and edit Rails-format encrypted credentials in plain Elixir, Phoenix and compiled releases.
- Support nested lookup without creating atoms, optional defaults with `get`, snapshots with `load` and `load!`, and custom or environment-specific paths.
- Accept `EX_CREDENTIALS_MASTER_KEY` and `RAILS_MASTER_KEY` as equivalent master key sources; reject conflicts without revealing values.
- Add `mix credentials.init`, `edit`, `show` and `validate` with private editor files, no-op preservation, authenticated writes and concurrency checks.
- Verify independent Ruby ↔ Elixir interoperability, real Rails CLI usage, and release startup without Ruby or Mix.
