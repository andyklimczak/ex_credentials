#!/usr/bin/env bash
# Run inside a minimal Elixir/OTP environment with the candidate checkout.
set -euo pipefail
unset EX_CREDENTIALS_MASTER_KEY RAILS_MASTER_KEY MIX_REBAR3 MIX_ARCHIVES
for tool in cc gcc clang make pkg-config ruby; do
  if command -v "$tool" >/dev/null; then
    printf 'Unexpected tool in pure consumer environment: %s\n' "$tool" >&2
    exit 1
  fi
done
roots=()
for root in /usr/lib /lib /usr/local/lib /usr/include /usr/local/include /opt; do
  [[ ! -d $root ]] || roots+=("$root")
done
libs=$(find -L "${roots[@]}" -type f \
  \( -name 'libyaml*.so*' -o -name 'libyaml*.a' -o -name 'yaml.h' \) -print -quit)
if [[ -n $libs ]]; then
  printf 'Unexpected YAML system library or header in pure consumer environment\n' >&2
  exit 1
fi
printf 'No native build tools, Ruby, or libyaml present.\n'
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export MIX_HOME="$work/mix" HEX_HOME="$work/hex"
mix local.hex --force
mix local.rebar --force
mix deps.get
MIX_ENV=test mix compile --warnings-as-errors
bash test/package/check.sh
bash test/release/smoke.sh
