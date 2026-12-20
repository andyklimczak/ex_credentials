## Review

- Correct: Against `f07fea6`, the tokenizer preserves mapping-key, mapping-value, and sequence-entry markers in order. The decoder requires `:key → node → :value → node` for each mapping pair and `:entry → node` for each list element. An omitted explicit key can no longer disappear: a missing node fails parsing, and a plain empty node resolves to `nil` and fails the string-key check. A quoted empty key remains `""`, and `nil` remains valid as a value. Paired fixtures cover quoted empty keys, null values, and ordinary block and flow lists. (`lib/ex_credentials/yaml/tokens.ex:236–245,319–328`; `lib/ex_credentials/yaml.ex:59–65,168–199`; `test/interop/round_trip.rb:104–183`)
- Correct: All three omitted-key fixtures assert the exact nil-key maps on older Rails or `InvalidKeyError` on newer Rails, and require Elixir to return `:unsupported_yaml` while preserving the authenticated plaintext bytes. The CLI regression separately requires a rejected edit to leave ciphertext byte-for-byte unchanged and readable by Rails. (`test/interop/round_trip.rb:161–176`; `test/interop/read_rails_helper.exs:143–150`; `test/interop/cli_cases.rb:119,141–146`)

No issues found.

- Merge verdict: **OK**. Static review only; tests were not run in this read-only review.