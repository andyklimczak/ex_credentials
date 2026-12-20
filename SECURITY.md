# Security

## Reporting a vulnerability

Use [GitHub's private vulnerability reporting form](https://github.com/andyklimczak/ex_credentials/security/advisories/new) if available, or contact the repository owner privately. Do not open a public issue with vulnerability details, master keys, encrypted application credentials, plaintext or crash dumps. Use synthetic fixtures to demonstrate the issue. Include the affected version, operating system, expected behavior and observed behavior.

## Handling credentials

- Store the master key separately from the encrypted file. Inject it at runtime or mount a private key file. Never put it in Git, build variables, release archives, images, command arguments or diagnostic output.
- ExCredentials authenticates files with OTP before decoding the Rails serialized string. It does not deserialize Ruby objects or evaluate YAML. Read only files from trusted sources; keep the credentials directory, key-file directory, editor command, and the process environment under your control.
- Treat `fetch`, `load`, `read`, OTP application configuration, and your running VM as plaintext-bearing. Limit VM access, debug endpoints, shell history, crash dumps, core dumps, and configuration dumps. Avoid release settings that persist evaluated runtime configuration to disk. `show` deliberately emits plaintext.
- Edit with a trusted, local, blocking editor. Disable editor swap, backups, telemetry, sync and plugins that export text. The temporary directory is private and is cleaned up after a normal or handled failure. No application can guarantee cleanup after an uncatchable kill or power failure. Inspect private `ex-credentials-*` temporary directories and remove leftovers securely before restarting a failed edit. Filesystem deletion does not guarantee physical erasure.
- Mix uses an exclusive sibling `<encrypted-file>.lock` directory and checks the original ciphertext and current key before replacing a file. Rails and other writers do not honor that lock. External changes made before the final check are rejected; serialize edits across tools to avoid a race with the final rename. Keep the target directories stable while writing. After a hard interruption, remove a stale lock only after confirming that no writer holds it. A changed edit installs a new `0600` ciphertext file owned by the editing account; ensure the runtime account can read the deployed copy.
- Initialization publishes a newly generated key before the encrypted file. If interrupted between those operations, keep the key, confirm the destination is unused and retry. An existing ciphertext or key is never overwritten by `init`. Files are published atomically for readers, but directory entries are not synced for power-loss durability. Keep a separate backup of the key and ciphertext.

This library does not manage master key backups, distribution or rotation. If a key is lost, restore the matching key from your secret storage. If a key is exposed, treat all credentials protected by it as exposed and rotate those credentials separately.
