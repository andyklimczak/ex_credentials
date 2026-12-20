## Review

- **Correct:** The parser rejects a node after a synthesized block colon while allowing the empty scalar that resolves to `nil`. The paired Rails and Elixir fixtures cover both the rejected misindented key and the valid explicit key with no value (`lib/ex_credentials/yaml/tokens.ex:129–184`, `test/interop/round_trip.rb:75–95, 144–158`).
- **Correct:** The guide documents the dash-prefixed sibling limitation. The paired fixtures expect Rails to accept the unquoted form and Elixir to reject it, and verify that both accept the quoted sibling and the indented list. Ordinary list and mapping controls are retained (`guides/usage.md:48`, `test/interop/round_trip.rb:118–165`, `test/interop/read_rails_helper.exs:106–143`).
- **Correct:** The CLI fixtures check that rejected edits leave ciphertext byte-identical and readable by Rails (`test/interop/cli_cases.rb:123–129`).

No issues found.

**Merge verdict: OK.** Read-only source and fixture review; tests were not run. The affected runtime checks are `test/interop/round_trip.rb` and `test/interop/cli_cases.rb`, both included in `bash scripts/verify`.