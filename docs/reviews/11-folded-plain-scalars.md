## Review

- **Correct — Psych parity.** Psych 5.1.2 and 5.3.1 use the same LF branch and line-start guard (`psych/scalar_scanner.rb:43–53` and `:44–54`, respectively). `lib/ex_credentials/yaml.ex:55–72` now preserves `on\nx`, `x\non`, and `on\n\nn`, while rejecting `on\nn` and ambiguous forms with the keyword on the last line. Other LF-containing text bypasses non-string resolution, including `:label\ncontinuation`.
- **Correct — Interop and scope.** The paired fixture and real `mix credentials.edit` assertions check parsed values and exact saved plaintext. The negative edit checks exact ciphertext equality after each rejection and confirms Rails can still reopen the file (`test/interop/rails_fixture.rb:40–56,115–118`, `test/interop/read_rails_helper.exs:17–24,71–90`, `test/interop/cli_cases.rb:75–92,113–118`). `README.md:86` limits the documented rejection to multiline plain scalars that Psych types as booleans or null.

No issues found.

**Merge verdict: OK.** Read-only source review; did not rerun the parent’s interop suites.