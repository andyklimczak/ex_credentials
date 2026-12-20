## Review

No issues found.

- The guard checks the source byte at each flow mapping-key token, including the synthetic mapping around an inline list pair. It rejects a literal `?` marker without rejecting implicit keys, quoted question marks, or omitted values. Block explicit keys remain unaffected. (`lib/ex_credentials/yaml/tokens.ex:126–151`, `deps/yamerl/src/yamerl_parser.erl:1694–1703,3762–3785`)
- The guard reuses the forward-only cursor. Each seek either stays at the current position or advances through the remaining UTF-8 source; it cannot rescan an earlier prefix. The existing input, token, heap, and time bounds still apply. (`lib/ex_credentials/yaml/tokens.ex:16–19,83–108,131–135`, `lib/ex_credentials/yaml.ex:22–26`)
- The Rails-paired fixtures cover the auditor input, inline list pairs, valid Rails explicit syntax that ExCredentials deliberately declines, and the accepted null and quoted controls. The CLI regression checks the controlled rejection, redaction, byte-for-byte unchanged ciphertext, and successful Rails reopen. (`test/interop/round_trip.rb:55–166,201–216`, `test/interop/cli_cases.rb:141–146`)

**Merge verdict: OK.** Verified the working-tree delta against `f53af20` by source inspection. I did not execute tests; `bash scripts/verify` runs the affected interop checks.