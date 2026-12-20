## Review

- Correct: The guard rejects an initial BOM immediately followed by a standalone `---`, without changing how ordinary BOM-prefixed mappings or markers on later lines are parsed. The Rails controls check both parsed values and exact plaintext bytes (`lib/ex_credentials/yaml/tokens.ex:85–101`, `test/interop/round_trip.rb:224–230`).
- Correct: The paired inline fixture asserts Rails’ exact interpretation of `\uFEFF--- {port: 443}` and requires Elixir to reject the same Rails-authored file (`test/interop/round_trip.rb:218–222`).
- Correct: The invalid-edit test checks both output streams for the synthetic secret, compares ciphertext byte for byte, and reopens the file with a fresh Rails reader (`test/interop/cli_cases.rb:119–132`, `test/interop/harness.rb:22–30`).

No issues found.

**Merge verdict: OK.** Static review against `3ae1a66`; tests were not run in this read-only review. The relevant runtime checks are `test/interop/round_trip.rb` and `test/interop/cli_cases.rb`, both invoked by `scripts/verify`.