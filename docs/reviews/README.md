# Independent release-candidate reviews

These are the saved reports from fresh read-only reviewers. They concern synthetic test data only and describe the revisions the reviewers saw; a reported `BLOCK` is a historical finding, not a verdict on the later fixes.

| Report | Disposition and verification |
| --- | --- |
| [01 — Read compatibility](01-read-compatibility.md) | Fixed dependency setup, documented configuration timing and dangling links, improved Psych scalar parity, and redacted key assertions in `c6cc175` and `830d13e`. The clean-checkout verification script and hosted matrix cover these behaviors. |
| [02 — File safety](02-file-safety.md) | Addressed destination aliases, lock cleanup, editor environment isolation, and leak-scanner error handling in `742a942` and `7523937`. Documented atomic visibility versus power-loss durability and the external-writer race; interruption and refusal cases are in `test/interop/cli_cases.rb`. |
| [03 — API and release](03-api-and-release.md) | Added lookup-path validation, editor environment isolation, controlled release leak scans and clearer migration/CLI instructions in `742a942`. |
| [04 — Follow-up](04-follow-up.md) | Confirmed the earlier corrections and found a remaining filesystem alias edge. That edge was fixed in `7523937`. |
| [05 — Final alias review](05-final-alias-review.md) | Confirmed closure of the alias findings and the Rails 7.0 negative-fixture approach. The complete hosted matrix passed. |
| [06 — YAML scalar parity](06-yaml-scalar-parity.md) | Confirmed the fixes for impossible dates and malformed exponent forms; identified separators-only base prefixes as an older-Psych conversion failure. The new oracle exercises Psych 5.1.2 and current Psych, and the CLI test verifies that rejecting these forms preserves the Rails-readable ciphertext. |
| [07 — Scalar follow-up](07-scalar-follow-up.md) | Confirmed the numeric fixes. Adjusted tab-only versus mixed timestamp separators, added explicit Ruby `Date`/`Time`/failure side assertions, and log the exact Psych version for the matrix. |
| [08 — libyaml boundary](08-libyaml-boundary.md) | Confirmed native cleanup, safe event construction and the paired Ruby/Elixir syntax regressions. Fixed spaced build paths and added a real release built there; documented OTP headers and that macOS is not yet verified. A compiled-project `show` is byte-exact; cold-start compiler output occurs before Mix invokes the task and is documented. |
| [09 — Native follow-up](09-native-follow-up.md) | Verified closure of the spaced-path finding, matching build prerequisites, and bounded, redacted native event parsing. |
| [10 — Unicode scalars](10-unicode-scalars.md) | Confirmed whole-keyword Unicode case folding in both directions, with quoted and nonmatching controls. Addressed the short folded-keyword finding by rejecting ambiguous multiline forms. Paired Ruby/Elixir and Mix preservation checks pass with Psych 5.1.2 and 5.3.1. |
| [11 — Folded plain scalars](11-folded-plain-scalars.md) | Verified that valid folded text is preserved, only Psych boolean/null spellings are refused, and rejected Mix edits leave Rails-readable ciphertext unchanged. Paired regressions passed with Psych 5.1.2 and 5.3.1. |
| [12 — Final safety](12-final-safety.md) | Refused writable non-sticky temporary roots and ancestors before writing plaintext; create private staging directories atomically. See the follow-up below. |
| [13 — Final API](13-final-api.md) | Confirmed lookup and snapshot semantics. Clarified snapshot shape handling and configured environments in Mix, and chose `VISUAL` for the quick start. |
| [14 — Final interoperability and packaging](14-final-interop.md) | Added metadata assertions, a build from the unpacked tarball, and fresh pinned Elixir and Phoenix release checks. Published source links can be pinned with `EX_CREDENTIALS_DOCS_REF`. |
| [15 — Final maintainability](15-final-maintenance.md) | Consolidated the build's guide list, kept the independent package manifest, and added successful `get/1` coverage at release startup. |
| [16 — Temporary-root follow-up](16-temp-root-follow-up.md) | Confirmed the editor and staging fix, including atomic creation, redacted errors and isolated subprocess environments. |

| [17 — Pure BEAM safety](17-beam-safety.md) | Reject pending and explicit unsafe properties; scan without starting yamerl’s constructor application; bound work even if the caller exits. |
| [18 — Pure BEAM interoperability](18-beam-interop.md) | Added paired Psych controls for folded blocks, EOF indicators, directives, warning recoveries, and surrogate escapes; rejected edits leave Rails-readable ciphertext unchanged. |
| [19 — Pure BEAM architecture](19-beam-architecture.md) | Pinned yamerl because the warning checks use its shipped record. Preserved depth errors and tested byte, depth and token boundaries. |
| [20 — Pure BEAM delivery](20-beam-delivery.md) | Isolated Hex/Rebar state, asserted a pure package manifest, and added a minimal-environment consumer gate without native tools or libyaml. |
| [21 — Pure BEAM follow-up](21-beam-follow-up.md) | Closed empty-tag, eight-digit surrogate, and first-line BOM/tab cases; checked exact size and token limits. |
| [22 — Pure BEAM boundary](22-beam-boundary.md) | Confirmed the initial adapter corrections and minimal consumer gate. Budget assertions report only booleans on failure. |
| [23 — Flow separators](23-flow-separators.md) | Paired Psych fixtures reject tight separators after plain keys. Replaced the proposed line index with a forward-only cursor and tested three million blank lines. |
| [24 — Flow cursor recheck](24-flow-cursor.md) | Confirmed scanner coordinate alignment, bounded cursor traversal, and preservation of Rails-readable ciphertext on rejected edits. |
| [25 — Inline YAML](25-inline-yaml.md) | Verified the flow-specific rules and found an omitted block separator check; retained the check and covered both plain and quoted block keys. |
| [26 — Inline YAML recheck](26-inline-yaml-recheck.md) | Confirmed block and inline separator behavior, the explicit string tag check, bounded traversal, and rejected-edit safety. |
| [27 — Block indentation](27-block-indentation.md) | Confirmed block mapping/list indentation and ciphertext preservation. Documented and tested refusal of unquoted dash-prefixed sibling keys after indentless lists, with quoted and indented controls. |
| [28 — Block indentation recheck](28-block-indentation-recheck.md) | Confirmed that synthetic separators cannot introduce nonempty values and that the regression fixtures preserve valid nulls, indentless lists, and Rails-readable ciphertext. |
| [29 — Structural markers](29-structural-markers.md) | Confirmed that map and list markers cannot disappear during decoding, and checked omitted-key rejection, valid empty string keys, and rejected-edit safety. |
| [30 — Inline explicit keys](30-inline-explicit-keys.md) | Confirmed safe refusal of explicit inline keys, preserving implicit null entries, quoted text, and Rails-readable ciphertext. |
| [31 — Block indicators](31-block-indicators.md) | Confirmed source checks for literal modifiers, indicator tabs, and explicit-key indentation; documented the equal-indent literal-key exception. |
| [32 — Explicit value tabs](32-explicit-value-tabs.md) | Confirmed rejection of tabs after explicit block value indicators, preservation of ordinary separators, and byte-identical ciphertext after rejected edits. |
| [33 — Document-end marker](33-document-end.md) | Confirmed the bounded preamble check and rejected-edit safety. Added the direct BOM-before-marker regression and verified it against both local Psych versions. |
| [34 — BOM and document start](34-bom-document-start.md) | Confirmed rejection of an initial BOM immediately before `---`, retained valid BOM-prefixed mappings, and checked unchanged ciphertext after a rejected edit. |

The code and reproducible proof are in [IMPLEMENTATION.md](../../IMPLEMENTATION.md). No report represents publication approval.
