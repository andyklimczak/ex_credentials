## Review

- **Filesystem alias blocker closed for supported stable POSIX paths.** Init rechecks that the ciphertext destination is absent after creating the key’s parent. It then compares actual parent directory identities and, for colocated files, requires portable ASCII basenames that differ after case folding. Both checks precede publication, and hard-link publication cannot overwrite an existing entry (`lib/ex_credentials/writer.ex:44–60`, `lib/ex_credentials/storage.ex:28–69,169–175`). Synthetic regressions verify that parent-symlink and soft-hyphen aliases are rejected and leave the destination directory empty (`test/interop/cli_cases.rb:17–29`).
- **Rails 7.0 negative fixtures retain the real ActiveSupport format.** The negatives use `ActiveSupport::EncryptedFile#write`, bypassing only `EncryptedConfiguration#write`’s preliminary YAML parse; positive fixtures still use `EncryptedConfiguration`. Unexpected exceptions report only their class, not their message or backtrace (`test/interop/rails_fixture.rb:3–10,47–66`, `test/interop/round_trip.rb:34–48`).

No issues found.

**Merge verdict: OK** for the targeted source and coverage review. Tests were left to the parent.