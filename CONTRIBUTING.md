# Contributing

ExCredentials is a standalone Elixir library for the Rails encrypted credentials format. Keep the public API small and usable without Phoenix or Ruby. Use OTP crypto and maintained dependencies. Do not weaken authentication or error redaction or add arbitrary deserialization, evaluation, or atoms derived from file contents.

## Verify a change

Run the following from a clean checkout on Linux with supported Elixir/OTP, Ruby, and Bundler:

```sh
mix local.hex --force
mix local.rebar --force
bash scripts/verify
```

The gate checks formatting, compilation, ExUnit, interoperability with ActiveSupport and the Rails CLI, release startup, HexDocs, and the unpacked Hex package. Ruby is an independent test reference, not a runtime dependency. The package checks build locally without publishing anything.

For install, onboarding, or deployment changes, also run `bash test/consumer/check.sh <full-commit-sha>` after the gate initializes the Ruby bundle. Pass a local Git URL as the optional second argument to test an unpushed commit. The script installs that revision into disposable Elixir and Phoenix projects and boots their production releases. CI also tests the package and release in a minimal Linux image without Ruby, native build tools, or libyaml.

Add regression tests for changed behavior, including negative controls. For Rails-format or file-selection changes, check both directions with the Ruby reference and report exact versions tested. Use only generated credentials in isolated temporary directories; clear ambient master-key variables and avoid exposing even test plaintext or keys on failures. Never commit keys, application credentials, plaintext dumps, or local caches.

For vulnerability reporting, follow [Security](SECURITY.md), not the public issue tracker.
