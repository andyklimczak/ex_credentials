# Contributing

Run `bash scripts/verify` from a clean checkout after installing Elixir, OTP, Hex, the libyaml build prerequisites in the README, Ruby and Bundler. Run `mix local.hex --force` if needed. The verification script uses Ruby only as an independent reference; it does not publish anything. After the gate installs the Ruby bundle, run `bash test/consumer/check.sh <full-commit-sha>` to install that revision from Git into fresh Elixir and Phoenix projects and verify their production releases. The consumer check downloads the Phoenix generator and dependencies and removes its temporary projects when done.

- Read [AGENTS.md](https://github.com/andyklimczak/ex_credentials/blob/master/AGENTS.md) and the [implementation checklist](https://github.com/andyklimczak/ex_credentials/blob/master/IMPLEMENTATION.md).
- Use generated, disposable credentials in isolated temporary directories. Never use a developer's application files or ambient master keys, even for reproduction. Do not echo plaintext or keys on failures.
- Add positive and negative regression tests. For changes to formatting or file selection, verify with the real Rails or ActiveSupport reference and report the exact versions used.
- Changes must preserve the single Rails credentials format and must not weaken authentication or error redaction.
- For vulnerability reporting, follow [Security](SECURITY.md), not the public issue tracker.
