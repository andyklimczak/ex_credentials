# Contributing

Run `bash scripts/verify` from a clean checkout after installing Elixir, OTP, Hex, rebar3, Ruby and Bundler. For local setup, run `mix local.hex --force` and `mix local.rebar --force` if needed. The verification script uses Ruby only as an independent reference; it does not publish anything.

- Read [AGENTS.md](https://github.com/andyklimczak/ex_credentials/blob/master/AGENTS.md) and the [implementation checklist](https://github.com/andyklimczak/ex_credentials/blob/master/IMPLEMENTATION.md).
- Use generated, disposable credentials in isolated temporary directories. Never use a developer's application files or ambient master keys, even for reproduction. Do not echo plaintext or keys on failures.
- Add positive and negative regression tests. For changes to formatting or file selection, verify with the real Rails or ActiveSupport reference and report the exact versions used.
- Changes must preserve the single Rails credentials format and must not weaken authentication or error redaction.
- For vulnerability reporting, follow [Security](SECURITY.md), not the public issue tracker.
