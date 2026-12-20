# Configuration and deployment

## Select the files and key

By default, lookups read `config/credentials.yml.enc` and use `config/master.key` as the key-file fallback. Relative paths are resolved under `:root`, which defaults to the current working directory. Put shared settings in `config/config.exs`:

```elixir
import Config
config :ex_credentials, :credentials, environment: :production
```

With `:environment` set, `config/credentials/<environment>.yml.enc` and `config/credentials/<environment>.key` each take precedence over the shared default independently. An invalid, unreadable or dangling environment-specific file does not fall back to the shared file. Override either selection with `:content_path` or `:key_path`; `ExCredentials.load/1`, `ExCredentials.load!/1` and `ExCredentials.read/1` accept options that override application settings.

An environment key takes precedence over the selected file, even when the environment key is invalid. Blank variables are ignored. Set `EX_CREDENTIALS_MASTER_KEY` or its equivalent `RAILS_MASTER_KEY` to exactly 32 hexadecimal characters, without surrounding whitespace. If both variables are nonblank they must match exactly. Key files may have a trailing newline. Store different environments' keys separately and add custom locations to your `.gitignore`.

## Read credentials at startup

For an Elixir app, add this to `config/runtime.exs` (replace `:my_app` with your application name):

```elixir
import Config
config :my_app, :mail_region, ExCredentials.fetch!([:mail, :region])
```

For Phoenix, replace the generated production `SECRET_KEY_BASE` lookup in `config/runtime.exs` with a credential lookup. Set `secret_key_base` in the encrypted YAML to a suitably generated value, such as one from `mix phx.gen.secret`. Keep the rest of the generated runtime configuration:

```elixir
# Inside the existing production block:
secret_key_base = ExCredentials.fetch!(:secret_key_base)
```

Keep path settings used by these lookups in `config/config.exs`, not earlier in `runtime.exs`: configuration declared in a file takes effect after that file finishes evaluating. If paths are known only at boot, call `ExCredentials.load!/1` with explicit options inside `runtime.exs`. Use one snapshot when reading several values. Editing the file does not update configuration values in an already-running application.

Build with `MIX_ENV=prod mix release` without credentials or keys. Deploy the encrypted file under the release process's working directory, or configure a specific path. Inject the key at boot or mount the key file separately. Do not bake plaintext or the key into build inputs or artifacts. Read the [security guidance](https://github.com/andyklimczak/ex_credentials/blob/master/SECURITY.md) before deploying or automating edits.

## Edit and validate

All Mix commands accept `--environment` (`-e`), `--root`, `--content-path` and `--key-path`. Mix does not infer an environment from `MIX_ENV`. When an environment is set in application config or selected with `-e`, `init` and `edit` target the environment-specific paths directly; `show` and `validate` use the same independent fallback as runtime. An environment-specific edit may use a shared key via an environment variable or explicit `--key-path`.

`VISUAL` takes precedence over `EDITOR`. Use a trusted editor that blocks until it exits, and quote individual editor arguments with spaces. There is no shell expansion. Mix writes require `mktemp` and a filesystem with hard links and same-filesystem atomic rename. Editing also requires a POSIX shell, `id` and `realpath`. Use a private temporary directory or a trusted sticky system directory (such as `/tmp`). When `init` creates both files in the same directory, use distinct names containing only ASCII letters, digits, dots, dashes and underscores; names must start and end with a non-dot character.

Edit saves the exact bytes from the editor, including comments and final newlines. Invalid YAML and failed editor exits are not saved; a no-op edit leaves the ciphertext untouched. `show` emits authenticated plaintext even when YAML is invalid. Run `mix compile` before `show` if you need byte-exact output, since Mix may report compilation progress before the task runs.

## Supported YAML

Use one UTF-8 mapping with unique string keys. An optional `...` document-end marker belongs after the document, not before it. Save as UTF-8 without a BOM, or put any opening `---` marker on a different line from the initial BOM. An omitted key (for example, a bare `?`) is not a string key; use `""` for an intentional empty string key. Nested maps, lists, strings, booleans, null, integers and finite decimal floats are supported. Quote literals such as `false`, `0012` or `2026-01-30` when you want strings. Use quoted or block syntax for plain multiline text that Psych would otherwise interpret as a boolean or null. YAML is limited to 4 MiB, 64 levels of collections, and bounded parser work (including a 100,000-token limit). Raw U+0085, U+2028, and U+2029 are refused because their line-break behavior can differ from Rails. Use LF or CRLF for line breaks, or double-quoted `\N`, `\L`, and `\P` for literal characters. Do not put a tab at the start of a line or after its initial spaces; use `\t` inside double quotes for a literal tab in that position. Other Unicode text, including emoji, is supported. Use the emoji itself or a full code point such as `\U0001F603`, not UTF-16 surrogate escapes such as `\uD83D\uDE03`. The surrogate-escape restriction also applies to otherwise literal text; use a double-quoted escaped backslash to write that spelling literally.

Validation rejects directives, aliases, anchors, merge keys, duplicate keys, extra documents, date/timestamp objects, and non-finite or sexagesimal numbers. The only supported explicit tag is `!!str` followed by whitespace and a scalar; use `!!str ""` for an empty string. Use literal blocks (`|`, `|-`, `|+`) or quoted strings instead of folded blocks (`>`), whose values can differ from Rails. Attach literal block modifiers directly to `|` and to each other, as in `|2-`. Use spaces, not tabs, after a block `-` or `?` indicator or the line-leading `:` paired with an explicit key. This does not restrict tabs after an ordinary `key:` separator. Use `null` for a final empty list item or terminate the bare `-` with a newline. Quote strings starting with `?`, or consisting only of `-` or `:`. In inline maps and lists, write `key: value` rather than an explicit `? key` entry, and put each key and its separator colon on the same line. Leave a space after the colon of a plain key before a delimiter (for example, `{key: }` for null), or write `null` explicitly. Quote inline scalar text starting with `:` or containing `:?`. Outside inline maps and lists, always separate a colon from an opening `[` or `{` with a space. Quote malformed or inconsistent numeric spellings such as `.e+5` or `0x_` to use them as strings. Indent values that start on the line below their key, and indent explicit key text that starts on the line below `?`. A block list or a literal block indicator may align with its key. A literal block used as an explicit key may align with `?`. If a sibling key immediately following an indentless list starts with `-`, quote that key or indent the list. The encrypted file format is Rails-compatible; this is not a general-purpose Ruby deserializer or a complete YAML implementation.
