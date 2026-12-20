#!/usr/bin/env bash
# Build without credentials, then launch the real OTP application with only
# the encrypted file and a separately supplied synthetic environment key.
set -euo pipefail
umask 077
unset EX_CREDENTIALS_MASTER_KEY RAILS_MASTER_KEY
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/project"/{config,lib} "$work/runtime" "$work/bin" "$work/home" "$work/runtime-tmp" "$work/editor-tmp"
build="$work/build with spaces"

# A deliberately restricted runtime PATH: no Ruby, Mix or external Erlang/Elixir.
for command in sh cat cp cut date dirname basename env grep head id mkdir readlink rm sed sort tr uname whoami; do
  path=$(command -v "$command") || exit 1
  ln -s "$path" "$work/bin/$command"
done

export EX_CREDENTIALS_PROJECT_PATH="$repo"
cat > "$work/project/mix.exs" <<'ELIXIR'
defmodule ReleaseSmoke.MixProject do
  use Mix.Project

  def project do
    [
      app: :release_smoke,
      version: "0.1.0",
      deps: [{:ex_credentials, path: System.fetch_env!("EX_CREDENTIALS_PROJECT_PATH")}]
    ]
  end

  def application, do: [mod: {ReleaseSmoke, []}, extra_applications: [:crypto]]
end
ELIXIR
cat > "$work/project/config/config.exs" <<'ELIXIR'
import Config
config :ex_credentials, :credentials, environment: :production
config :yamerl, :node_mods, :invalid_constructor_configuration
ELIXIR
cat > "$work/project/config/runtime.exs" <<'ELIXIR'
import Config
snapshot = ExCredentials.load!()
value = ExCredentials.fetch!([:nested, :token])

unless get_in(snapshot, ["nested", "token"]) == value and
         ExCredentials.get([:nested, :token]) == value and is_nil(ExCredentials.get(:missing)) do
  raise "runtime lookup mismatch"
end

config :release_smoke, :boot_value, value
ELIXIR
cat > "$work/project/lib/release_smoke.ex" <<'ELIXIR'
defmodule ReleaseSmoke do
  use Application

  @impl true
  def start(_type, _args) do
    value = Application.fetch_env!(:release_smoke, :boot_value)
    actual = :crypto.hash(:sha256, value) |> Base.encode16(case: :lower)

    if actual != System.fetch_env!("EXPECTED_DIGEST") or Code.ensure_loaded?(Mix) or
         Enum.any?(Application.started_applications(), &(elem(&1, 0) == :yamerl)) or
         Enum.any?(["ruby", "mix", "cc", "make", "pkg-config"], &System.find_executable/1) do
      raise "release runtime verification failed"
    end

    {:ok, supervisor} = Supervisor.start_link([], strategy: :one_for_one)
    IO.puts("ExCredentials release booted")
    spawn(fn -> System.stop(0) end)
    {:ok, supervisor}
  end
end
ELIXIR

(cd "$work/project" && export MIX_ENV=prod MIX_BUILD_PATH="$build" && mix deps.get && mix release --overwrite)

# Generate the credentials after the release is built. A different shared
# document makes an incorrect path selection detectable at app startup.
hex() { od -An -tx1 -N "$1" /dev/urandom | tr -d ' \n'; }
key=$(hex 16)
wrong_key=$(hex 16)
value=$(hex 24)
fallback_value=$(hex 24)
expected=$(printf '%s' "$value" | sha256sum | cut -d ' ' -f 1)
cat > "$work/editor" <<'SH'
#!/bin/sh
exec cp -- "$SYNTHETIC_INPUT" "$1"
SH
chmod 700 "$work/editor"
(
  cd "$repo"
  export MIX_ENV=test EX_CREDENTIALS_MASTER_KEY="$key" VISUAL= EDITOR="$work/editor"
  export SYNTHETIC_INPUT="$work/input" TMPDIR="$work/editor-tmp"
  mix credentials.init --root "$work/runtime"
  printf 'nested: {token: "%s"}\n' "$fallback_value" > "$SYNTHETIC_INPUT"
  mix credentials.edit --root "$work/runtime"
  mix credentials.init --root "$work/runtime" --environment production
  printf 'nested: {token: "%s"}\n' "$value" > "$SYNTHETIC_INPUT"
  mix credentials.edit --root "$work/runtime" --environment production
  rm -f -- "$SYNTHETIC_INPUT"
)
release="$build/rel/release_smoke/bin/release_smoke"

boot() (
  cd "$work/runtime"
  timeout 40s env -i \
    PATH="$work/bin" HOME="$work/home" TMPDIR="$work/runtime-tmp" \
    RELEASE_TMP="$work/runtime-tmp" RELEASE_DISTRIBUTION=none \
    ERL_CRASH_DUMP_SECONDS=0 ERL_FLAGS="+S 2:2 +SDio 1 +SDcpu 1" \
    EXPECTED_DIGEST="$expected" "$@" "$release" start
)

if ! boot "EX_CREDENTIALS_MASTER_KEY=$key" > "$work/positive.log" 2>&1 ||
   ! grep -qx 'ExCredentials release booted' "$work/positive.log"; then
  printf '%s\n' 'release did not boot with the separately supplied key' >&2
  # No child output: errors can contain paths or configuration dumps.
  exit 1
fi
if boot "RAILS_MASTER_KEY=$wrong_key" > "$work/negative.log" 2>&1 ||
   ! grep -q 'could not be authenticated' "$work/negative.log"; then
  printf '%s\n' 'release did not fail closed with the wrong key' >&2
  exit 1
fi
if ! boot "RAILS_MASTER_KEY=$key" > "$work/legacy.log" 2>&1 ||
   ! grep -qx 'ExCredentials release booted' "$work/legacy.log"; then
  printf '%s\n' 'release did not boot with RAILS_MASTER_KEY' >&2
  exit 1
fi

# Literal byte scan, not a guarantee against memory dumps or encoded copies.
# Read patterns on stdin and discard matched lines. Check both positive control
# and a successful no-match exit, rather than treating I/O errors as no match.
scan_for_markers() {
  printf '%s\n' "$key" "$wrong_key" "$value" "$fallback_value" | grep -rFaf - "$@" > /dev/null
}
printf '%s\n' "$value" > "$work/planted-marker"
if ! scan_for_markers "$work/planted-marker"; then
  printf '%s\n' 'leak scanner missed the positive control' >&2
  exit 1
fi
scan_roots=("$build" "$work/runtime" "$work/home" "$work/runtime-tmp" "$work/editor-tmp" "$work"/*.log)
if scan_for_markers "${scan_roots[@]}"; then
  printf '%s\n' 'synthetic master key or plaintext found in release output' >&2
  exit 1
elif [[ $? != 1 ]]; then
  printf '%s\n' 'release output scan failed' >&2
  exit 1
fi
unexpected=$(find "${scan_roots[@]}" \( -name '*.key' -o -name 'credentials.yml' \) -print -quit)
if [[ -n "$unexpected" ]]; then
  printf '%s\n' 'unexpected key or plaintext file present' >&2
  exit 1
fi
printf '%s\n' 'Release smoke passed without Ruby or Mix on the runtime PATH.'
