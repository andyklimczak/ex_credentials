#!/usr/bin/env bash
# Inspect the package locally without publishing or writing into the checkout.
set -euo pipefail
umask 077
unset EX_CREDENTIALS_MASTER_KEY RAILS_MASTER_KEY
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
if ! mix hex.build --output "$work/package.tar" > "$work/build.log" 2>&1; then
  printf '%s\n' 'Hex package build failed' >&2
  exit 1
fi
tar -xOf "$work/package.tar" contents.tar.gz > "$work/contents.tar.gz"
tar -tzf "$work/contents.tar.gz" | LC_ALL=C sort > "$work/actual"
{
  printf '%s\n' CHANGELOG.md CONTRIBUTING.md LICENSE Makefile README.md SECURITY.md mix.exs c_src/yaml_events.c
  # Only tracked Elixir source belongs under lib/.
  git ls-files -z -- lib | while IFS= read -r -d '' path; do
    case "$path" in
      *.ex) printf '%s\n' "$path" ;;
      *) printf '%s\n' 'unexpected tracked file under lib/' >&2; exit 1 ;;
    esac
  done
} | LC_ALL=C sort > "$work/expected"
if ! cmp -s "$work/actual" "$work/expected"; then
  printf '%s\n' 'unexpected or missing files in local Hex package' >&2
  exit 1
fi
tar -xOf "$work/package.tar" metadata.config > "$work/metadata"
if ! grep -q '<<"elixir_make">>' "$work/metadata" || grep -q '<<"ex_doc">>\|<<"yamerl">>' "$work/metadata"; then
  printf '%s\n' 'unexpected Hex package dependencies' >&2
  exit 1
fi
printf '%s\n' 'Local Hex tarball inspected successfully (no publication).'
