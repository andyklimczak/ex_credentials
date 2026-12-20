# ExCredentials maintenance instructions

Work only in this repository. Read `README.md`, `CONTRIBUTING.md`, and `SECURITY.md` before changing behavior.

- Support only the Rails encrypted credentials format. Keep the public API small, runtime independent of Ruby and Phoenix, and use OTP crypto and maintained dependencies. Do not weaken authentication, parsing, or error redaction.
- Use synthetic credentials in disposable directories, never ambient keys or application files. Restore test environment changes. Keep keys and plaintext out of diagnostics, test diffs, Git, and build artifacts. `mix credentials.show` is the explicit plaintext exception; capture only synthetic output in tests.
- Add and run regression tests for changed behavior. Verify format changes independently on both the Ruby and Elixir sides, with negative controls and exact version claims.
- Follow the current request for commit and push permission. Review staged paths, excluding credentials, caches, and local agent state. Never force-push. Tags, releases, publication, and repository settings changes require separate owner approval.
