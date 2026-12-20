#!/usr/bin/env bash
# Verify onboarding at a pinned Git revision in fresh Mix and Phoenix projects.
set -euo pipefail
umask 077
unset EX_CREDENTIALS_MASTER_KEY RAILS_MASTER_KEY VISUAL EDITOR SECRET_KEY_BASE PHX_SERVER MIX_ENV
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
rev=${1:?usage: bash test/consumer/check.sh candidate-commit [git-url]}
url=${2:-https://github.com/andyklimczak/ex_credentials.git}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export BUNDLE_GEMFILE="$repo/test/interop/Gemfile"
export BUNDLE_PATH="${BUNDLE_PATH:-$repo/vendor/bundle}"
export ACTIVE_SUPPORT_VERSION=8.1.4.1 TEST_RAILS_CLI=1
unset PSYCH_VERSION
unset MIX_ARCHIVES MIX_REBAR3
export MIX_HOME="$work/mix" HEX_HOME="$work/hex" ERL_FLAGS='+S 4:4'
mkdir -p "$MIX_HOME" "$HEX_HOME" "$work/bin" "$work/home" "$work/runtime-tmp"

step() {
  local label=$1
  shift
  if ! "$@" > "$work/step.log" 2>&1; then
    printf 'Consumer check failed: %s\n' "$label" >&2
    return 1
  fi
}

for name in sh cat cp cut date dirname basename env grep head id mkdir readlink rm sed sort tr uname whoami; do
  ln -s "$(command -v "$name")" "$work/bin/$name"
done
step 'install Hex in temporary archives' mix local.hex --force
step 'install Rebar in temporary Mix home' mix local.rebar --force
step 'install Phoenix generator in temporary archives' mix archive.install hex phx_new 1.8.19 --force
step 'check isolated Rails reference bundle' bundle check
cd "$work"
step 'generate Elixir project' mix new elixir_consumer --sup
step 'generate Phoenix project' mix phx.new phoenix_consumer --no-ecto --no-assets --no-install

hex() { od -An -tx1 -N "$1" /dev/urandom | tr -d ' \n'; }

exercise() (
  app=$1
  cd "$work/$app"
  RUBYOPT='' CANDIDATE_URL="$url" CANDIDATE_REV="$rev" ruby -e '
    file = "mix.exs"
    source = File.read(file)
    dep = "{:ex_credentials, git: #{ENV.fetch("CANDIDATE_URL").inspect}, ref: #{ENV.fetch("CANDIDATE_REV").inspect}},"
    abort "generator dependency layout changed" unless source.sub!(/(defp deps do\n    \[)/, "\\1\n      #{dep}")
    File.write(file, source)
  '
  git init -q
  printf '\nconfig/master.key\nconfig/credentials/*.key\n' >> .gitignore
  step "$app: fetch the Git dependency" mix deps.get
  test "$(git -C deps/ex_credentials rev-parse HEAD)" = "$rev"
  step "$app: initialize credentials" mix credentials.init
  git check-ignore -q config/master.key
  if git check-ignore -q config/credentials.yml.enc; then
    printf '%s\n' 'The encrypted file should not be ignored' >&2
    return 1
  fi
  cat > "$work/editor" <<'SH'
#!/bin/sh
awk '
  $0 == "{}" {
    while ((getline line < ENVIRON["SYNTHETIC_INPUT"]) > 0) print line
    replaced++
    next
  }
  { print }
  END { if (replaced != 1) exit 1 }
' "$1" > "$1.new" && mv -- "$1.new" "$1"
SH
  chmod 700 "$work/editor"
  export SYNTHETIC_INPUT="$work/input" VISUAL="$work/editor"
  awk '/^```yaml$/ { example = 1; next } example && /^```$/ { exit } example { print }' \
    "$repo/README.md" > "$SYNTHETIC_INPUT"
  test -s "$SYNTHETIC_INPUT"
  step "$app: replace the init placeholder with the README mapping" mix credentials.edit
  step "$app: validate the mapping" mix credentials.validate
  if [[ $app == elixir_consumer ]]; then
    mkdir -p config
    cat > config/runtime.exs <<'ELIXIR'
import Config
config :elixir_consumer, :example_api_key, ExCredentials.fetch!([:example_service, :api_key])
ELIXIR
    step "$app: read the README key at boot" mix run -e '
      unless Application.fetch_env!(:elixir_consumer, :example_api_key) == "fake-api-key-not-a-secret" do
        raise "consumer runtime config did not match"
      end
    '
    # Key-source negative controls must reach the lookup, not fail at boot.
    mv config/runtime.exs "$work/elixir-runtime.exs"
  fi
  step "$app: read required, optional and snapshot values" mix run -e '
    unless ExCredentials.fetch!([:example_service, :api_key]) == "fake-api-key-not-a-secret" and
             ExCredentials.get(:missing) == nil and
             match?(%{"example_service" => %{"api_key" => "fake-api-key-not-a-secret"}}, ExCredentials.load!()) do
      raise "consumer lookup did not match"
    end
  '

  # Swap in Rails-generated files unchanged and exercise each master key source.
  value=$(hex 64)
  key=$(hex 16)
  other=$(hex 16)
  printf 'secret_key_base: "%s"\nexample_service: {api_key: migrated-fake-key}\nmail: {enabled: false, region: migrated, address: null}\n' "$value" > "$SYNTHETIC_INPUT"
  rails_dir="$work/rails-$app"
  mkdir "$rails_dir"
  printf '%s\n' "$key" > "$rails_dir/master.key"
  step "$app: write credentials with the Rails reference" env SYNTHETIC_RAILS_DIR="$rails_dir" bundle exec ruby -r "$repo/test/interop/rails_fixture.rb" -e '
    dir = ENV.fetch("SYNTHETIC_RAILS_DIR")
    conf = ActiveSupport::EncryptedConfiguration.new(config_path: File.join(dir, "credentials.yml.enc"),
      key_path: File.join(dir, "master.key"), env_key: "", raise_if_missing_key: true)
    conf.write(File.read(ENV.fetch("SYNTHETIC_INPUT")))
    abort "Rails reference did not reread its file" unless conf.config.dig(:mail, :region) == "migrated"
  '
  cp "$rails_dir/credentials.yml.enc" config/credentials.yml.enc
  cp "$rails_dir/master.key" config/master.key
  lookup='unless ExCredentials.fetch!([:mail, :region]) == "migrated", do: raise("Rails migration lookup failed")'
  step "$app: migrate via key file, preserving false and null" mix run -e "
    $lookup
    unless ExCredentials.get([\"mail\", \"enabled\"], true) == false and
             ExCredentials.fetch([:mail, :address]) == {:ok, nil} and
             ExCredentials.fetch([:mail, :missing]) == :error do
      raise \"migrated consumer lookup did not match\"
    end
  "
  printf '%s\n' "$other" > config/master.key
  step "$app: Elixir environment key takes precedence" env EX_CREDENTIALS_MASTER_KEY="$key" mix run -e "$lookup"
  step "$app: Rails environment key takes precedence" env RAILS_MASTER_KEY="$key" mix run -e "$lookup"
  step "$app: conflicting key variables fail closed" env EX_CREDENTIALS_MASTER_KEY="$key" RAILS_MASTER_KEY="$other" mix run -e '
    unless ExCredentials.fetch(:secret_key_base) == {:error, :conflicting_key_sources}, do: raise("expected conflict")
  '
  printf '%s\n' "$key" > config/master.key
  step "$app: blank key variables fall back to the file" env EX_CREDENTIALS_MASTER_KEY=' ' RAILS_MASTER_KEY='' mix run -e "$lookup"
  cmp -s config/credentials.yml.enc "$rails_dir/credentials.yml.enc"

  if [[ $app == elixir_consumer ]]; then
    mv "$work/elixir-runtime.exs" config/runtime.exs
    runtime_value='Application.fetch_env!(:elixir_consumer, :example_api_key)'
    expected=$(printf '%s' migrated-fake-key | sha256sum | cut -d ' ' -f 1)
  else
    ruby -e '
      path = "config/runtime.exs"
      text = File.read(path)
      abort "generator runtime config changed" unless text.sub!(/^  secret_key_base =\n.*?^      """\n/m,
        "  secret_key_base = ExCredentials.fetch!(:secret_key_base)\n")
      File.write(path, text)
    '
    runtime_value='PhoenixConsumerWeb.Endpoint.config(:secret_key_base)'
    expected=$(printf '%s' "$value" | sha256sum | cut -d ' ' -f 1)
  fi

  # A supervised test task runs after the generated children (including the
  # Phoenix endpoint) start. No keys or credential values are build inputs.
  cat > lib/consumer_release_probe.ex <<ELIXIR
defmodule ConsumerReleaseProbe do
  def check do
    if expected = System.get_env("EXPECTED_DIGEST") do
      actual = :crypto.hash(:sha256, $runtime_value) |> Base.encode16(case: :lower)

      if actual == expected and not Code.ensure_loaded?(Mix) and
           not Enum.any?(["mix", "ruby", "cc", "make", "pkg-config"], &System.find_executable/1) do
        IO.puts("Consumer release started")
        System.stop(0)
      else
        System.stop(1)
      end
    end
  end
end
ELIXIR
  ruby -e '
    path = Dir["lib/*/application.ex"].fetch(0)
    text = File.read(path)
    abort "generator supervision layout changed" unless text.sub!("Supervisor.start_link(children, opts)",
      "Supervisor.start_link(children ++ [{Task, &ConsumerReleaseProbe.check/0}], opts)")
    File.write(path, text)
  '
  runtime="$work/runtime-$app"
  mkdir -p "$runtime/config"
  mv config/credentials.yml.enc "$runtime/config/"
  rm -f config/master.key "$SYNTHETIC_INPUT"
  step "$app: assemble a production release without credentials" env MIX_ENV=prod mix release
  if [[ $app == phoenix_consumer ]]; then
    awk -F'"' '/"phoenix":/ {print "Phoenix dependency: " $4}' mix.lock
  fi
  release="$PWD/_build/prod/rel/$app/bin/$app"
  cd "$runtime"
  step "$app: boot with credentials and no Ruby, Mix or build tools" \
    timeout 40s env -i PATH="$work/bin" HOME="$work/home" TMPDIR="$work/runtime-tmp" \
    RELEASE_TMP="$work/runtime-tmp" RELEASE_DISTRIBUTION=none ERL_CRASH_DUMP_SECONDS=0 \
    ERL_FLAGS='+S 2:2 +SDio 1 +SDcpu 1' EX_CREDENTIALS_MASTER_KEY="$key" \
    EXPECTED_DIGEST="$expected" "$release" start
  grep -qx 'Consumer release started' "$work/step.log"
  printf '%s: Git install, init/edit, Rails migration, key sources and production release passed.\n' "$app"
)

exercise elixir_consumer
exercise phoenix_consumer
