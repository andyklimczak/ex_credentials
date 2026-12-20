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
  printf '%s\n' CHANGELOG.md CONTRIBUTING.md LICENSE README.md SECURITY.md mix.exs guides/usage.md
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
if [[ $(grep -o '{<<"name">>,<<"[^"]*">>}' "$work/metadata" | LC_ALL=C sort) != $'{<<"name">>,<<"ex_credentials">>}\n{<<"name">>,<<"yamerl">>}' ]] ||
   ! grep -Fq '{<<"requirement">>,<<"== 0.10.0">>}' "$work/metadata"; then
  printf '%s\n' 'unexpected Hex package dependencies' >&2
  exit 1
fi
# On release CI compare the packaged version to the tag, not a second version constant.
version=$(elixir -e 'Mix.start(); Code.require_file("mix.exs"); IO.write(Mix.Project.config()[:version])')
if [[ -n ${RELEASE_TAG:-} && $RELEASE_TAG != "v$version" ]]; then
  printf '%s\n' 'Git tag does not match the package version' >&2
  exit 1
fi
for field in '{<<"name">>,<<"ex_credentials">>}.' "{<<\"version\">>,<<\"$version\">>}." \
             '{<<"licenses">>,[<<"MIT">>]}.' '{<<"build_tools">>,[<<"mix">>]}.'; do
  if ! grep -Fqx "$field" "$work/metadata"; then
    printf '%s\n' 'unexpected Hex package metadata' >&2
    exit 1
  fi
done

mkdir "$work/package"
tar -xzf "$work/contents.tar.gz" -C "$work/package"
if ! (
  cd "$work"
  MIX_INSTALL_DIR="$work/install" MIX_ENV=prod elixir -e '
    Mix.install([{:ex_credentials, path: Path.expand("package")}])
    unless ExCredentials.YAML.parse("ready: true\n") == {:ok, %{"ready" => true}} do
      raise "unpacked package did not load its YAML parser"
    end
  '
) > "$work/consumer.log" 2>&1; then
  printf '%s\n' 'unpacked Hex package smoke check failed' >&2
  exit 1
fi
printf '%s\n' 'Local Hex tarball inspected and smoke-tested successfully (no publication).'
