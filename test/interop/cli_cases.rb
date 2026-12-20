# frozen_string_literal: true

require_relative "harness"

Dir.mktmpdir("ex-credentials-cli-") do |dir|
  temp = File.join(dir, "editor-temp")
  FileUtils.mkdir(temp, mode: 0o700)
  # All children use a private empty temp root so cleanup is observable.
  child_env = { "TMPDIR" => temp }
  input = File.join(dir, "synthetic-editor-input")
  marker = "synthetic-secret-#{SecureRandom.hex(12)}"
  custom_env_content = File.join(dir, "config/credentials/staging.yml.enc")
  custom_env_key = File.join(dir, "config/credentials/staging.key")
  shared_content = File.join(dir, "config/credentials.yml.enc")
  shared_key = File.join(dir, "config/master.key")

  # Different path strings can name the same absent destination through
  # a parent symlink. Never leave raw key bytes at that ciphertext path.
  actual = File.join(dir, "actual")
  linked = File.join(dir, "linked")
  FileUtils.mkdir(actual, mode: 0o700)
  File.symlink(actual, linked)
  alias_content = File.join(actual, "shared.enc")
  alias_key = File.join(linked, "shared.enc")
  mix_credentials("init", dir, "--content-path", alias_content, "--key-path", alias_key, env: child_env, failure: "distinct destinations")
  abort "Aliased destinations were populated" unless Dir.empty?(actual)
  mix_credentials("init", dir, "--content-path", alias_content, "--key-path", File.join(actual, "shared\u00ad.enc"),
    env: child_env, failure: "use portable ASCII filenames")
  abort "Rejected destinations were populated" unless Dir.empty?(actual)

  mix_credentials("init", dir, env: child_env)
  abort "Mix generated key permissions are unsafe" unless File.stat(shared_key).mode & 0o777 == 0o600
  abort "Mix initialized credentials unreadable in Rails" unless reference(shared_content, shared_key).config.empty?
  original_ciphertext = File.binread(shared_content)
  original_key = File.binread(shared_key)
  mix_credentials("init", dir, env: child_env, failure: "already exists")
  abort "Mix init changed existing credentials" unless File.binread(shared_content) == original_ciphertext && File.binread(shared_key) == original_key

  # If only a key exists, keep it byte-for-byte and use it; a second write of
  # identical initial plaintext must still use a fresh nonce.
  second = File.join(dir, "second.enc")
  mix_credentials("init", dir, "--content-path", second, env: child_env)
  abort "Existing key replaced" unless File.binread(shared_key) == original_key
  abort "Independent nonces should differ" if File.binread(second).split("--")[1] == original_ciphertext.split("--")[1]
  abort "Second Mix init unreadable in Rails" unless reference(second, shared_key).config.empty?

  mix_credentials("validate", dir, "-e", "staging", env: child_env)
  mix_credentials("init", dir, "--environment", "staging", env: child_env)
  abort "Environment-specific files missing" unless File.exist?(custom_env_key) && reference(custom_env_content, custom_env_key).config.empty?
  mix_credentials("validate", dir, "--environment", "staging", env: child_env)

  # Greenfield with an environment key: do not generate a key file.
  env_content = File.join(dir, "env-source.enc")
  absent_key = File.join(dir, "must-not-be-created.key")
  hex = ActiveSupport::EncryptedFile.generate_key
  env_only = child_env.merge("EX_CREDENTIALS_MASTER_KEY" => hex)
  mix_credentials("init", dir, "--content-path", env_content, "--key-path", absent_key, env: env_only, redact: [hex])
  abort "Unexpected key file" if File.exist?(absent_key)
  File.write(absent_key, hex, perm: 0o600)
  abort "Env-only init unreadable in Rails" unless reference(env_content, absent_key).config.empty?
  File.unlink(absent_key)
  File.binwrite(input, RailsFixture::YAML_TEXT.b)
  mix_credentials("edit", dir, "--content-path", env_content, "--key-path", absent_key,
    env: env_only.merge("RAILS_MASTER_KEY" => hex, "EDITOR" => editor(dir, "write", input)), redact: [hex])
  abort "Edit unexpectedly wrote a key file" if File.exist?(absent_key)
  File.write(absent_key, hex, perm: 0o600)
  abort "Env-only edit unreadable in Rails" unless reference(env_content, absent_key).read.b == RailsFixture::YAML_TEXT.b

  # Start again with a genuinely Rails-authored document, then edit from Mix.
  reference(shared_content, shared_key).write(RailsFixture::YAML_TEXT)
  check(shared_content, shared_key, "rich", RailsFixture::YAML_TEXT.b)
  rails_ciphertext = File.binread(shared_content)
  mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "nothing")))
  abort "No-op edited ciphertext" unless File.binread(shared_content) == rails_ciphertext

  # Reject unsafe temporary directory permissions before creating an editor file.
  shared_temp = File.join(dir, "shared-temp")
  nested_temp = File.join(shared_temp, "nested")
  FileUtils.mkdir_p(nested_temp, mode: 0o700)
  File.chmod(0o777, shared_temp)
  launched = File.join(dir, "editor-launched")
  marking_editor = File.join(dir, "marking-editor")
  File.write(marking_editor, %Q(#!/bin/sh\nprintf ran > "$EDITOR_MARKER"\n), perm: 0o700)
  [shared_temp, nested_temp].each do |unsafe_temp|
    mix_credentials("edit", dir, env: child_env.merge("TMPDIR" => unsafe_temp, "EDITOR" => marking_editor, "EDITOR_MARKER" => launched),
      failure: "use a trusted private or sticky temporary directory")
    abort "Unsafe temporary root reached the editor" if File.exist?(launched)
    abort "Unsafe temporary root changed ciphertext" unless File.binread(shared_content) == rails_ciphertext
  end
  abort "Unsafe root left editor files" unless Dir.glob(File.join(shared_temp, "**/ex-credentials-*")).empty?

  # A trusted sticky shared root (as used for /tmp) still permits editing.
  File.chmod(0o1777, shared_temp)
  mix_credentials("edit", dir, env: child_env.merge("TMPDIR" => shared_temp, "EDITOR" => editor(dir, "nothing")))
  abort "Sticky temporary root changed ciphertext or left editor files" unless File.binread(shared_content) == rails_ciphertext && Dir.glob(File.join(shared_temp, "**/ex-credentials-*")).empty?

  # Include an LF-free final line and Unicode to check literal byte preservation.
  changed = (RailsFixture::YAML_TEXT + "# keep this last comment ☃\nproof: #{marker}\nextra: kept").b
  File.binwrite(input, changed)
  mix_credentials("edit", dir, env: child_env.merge("VISUAL" => editor(dir, "replace", input), "EDITOR" => "missing-editor"), redact: [marker, original_key.strip])
  read_by_rails = reference(shared_content, shared_key)
  abort "Rails did not read exact edited bytes and values" unless read_by_rails.read.b == changed && read_by_rails.config[:proof] == marker && read_by_rails.config[:extra] == "kept"
  flags = read_by_rails.config.fetch(:unicode_keywords)
  abort "A Mix save changed Rails Unicode booleans" unless flags.values_at(:long_s_false, :ligature_off, :long_s_yes) == [false, false, true]
  abort "A Mix save changed quoted keywords" unless flags.values_at(:quoted_long_s, :quoted_ligature) == ["falſe", "oﬀ"]
  abort "A Mix save changed folded strings" unless read_by_rails.config.fetch(:folded_strings) == {
    keyword_first: "on\nx", keyword_last: "x\non", blank_line: "on\n\nn",
    unicode: "yeſ\nx", symbol_like: ":label\ncontinuation"
  }
  check(shared_content, shared_key, "unicode_edit", changed)
  shown = mix_credentials("show", dir, env: child_env)
  abort "Mix show changed plaintext bytes or mixed in build output" unless shown == changed
  mix_credentials("validate", dir, env: child_env, redact: [marker, original_key.strip])

  # Rails edits through its actual ActiveSupport editor pathway, not Elixir.
  returned = "# Rails edit ⚡\n".b + RailsFixture::YAML_TEXT.b
  reference(shared_content, shared_key).change { |file| file.binwrite(returned) }
  check(shared_content, shared_key, "rich", returned)
  saved = File.binread(shared_content)

  File.binwrite(input, "#{marker}: [unclosed")
  mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "write", input)), failure: "valid UTF-8 YAML", redact: [marker])
  ["%YAML 1.3\n---\n#{marker}: value\n", "#{marker}: \"left\u007fright\"\n", "#{marker}: %word\n", "#{marker}: \"\\uD83D\\uDE03\"\n",
    "#{marker}: {a:}", "#{marker}: [a:]", "#{marker}: [a:?]", "#{marker}: {a:?}",
    "first:\n#{marker}\nsecond: ok\n", "first:\n\"#{marker}\"\nsecond: ok\n",
    "x: | +\n  #{marker}\n", "x:\n  -\t#{marker}\n", "?\na\n: #{marker}\n",
    "? key\n:\t#{marker}\n", "? key\n: \t#{marker}\n", "...\nport: 443\nproof: #{marker}\n",
    "\uFEFF---\nport: 443\nproof: #{marker}\n"].each do |text|
    File.binwrite(input, text)
    mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "write", input)), failure: "valid UTF-8 YAML", redact: [marker])
    abort "Invalid YAML syntax replaced ciphertext" unless File.binread(shared_content) == saved
    abort "Rails cannot reopen credentials after a rejected edit" unless reference(shared_content, shared_key).config[:region] == "local"
  end
  ["\u0085", "\u2028", "\u2029"].each do |separator|
    text = "proof: #{marker}#{separator}extra: kept\n"
    RailsFixture.with_credentials(text) do |config, _path, _key|
      abort "Unexpected Rails Unicode separator handling" unless config.config[:proof] == marker && config.config[:extra] == "kept"
    end
    File.binwrite(input, text)
    mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "write", input)), failure: "unsupported YAML", redact: [marker])
    abort "Unsupported Unicode separator replaced ciphertext" unless File.binread(shared_content) == saved
    abort "Rails cannot reopen credentials after a rejected edit" unless reference(shared_content, shared_key).config[:region] == "local"
  end
  ["%YAML 1.1\n#{marker}: value\n", "#{marker}: >+\n  hello\n", "#{marker}:\n  -", "#{marker}: {\"a\"\n  :}",
    "a:\n?\nb: #{marker}\n", "x: {a: ? #{marker}}"].each do |text|
    File.binwrite(input, text)
    mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "write", input)), failure: "unsupported YAML", redact: [marker])
    abort "Unsupported YAML replaced ciphertext" unless File.binread(shared_content) == saved
    abort "Rails cannot reopen credentials after a rejected edit" unless reference(shared_content, shared_key).config[:region] == "local"
  end
  %w[.e+5 0x_ 0b_ +0_].each do |scalar|
    File.binwrite(input, "#{marker}: #{scalar}\n")
    mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "write", input)), failure: "unsupported YAML", redact: [marker])
  end
  abort "Malformed scalar replaced Rails-readable ciphertext" unless File.binread(shared_content) == saved
  ["yeſ\n\n  n", "on\n\n  n"].each do |folded|
    File.binwrite(input, "#{marker}: #{folded}\n")
    mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "write", input)), failure: "unsupported YAML", redact: [marker])
    abort "Ambiguous folded scalar replaced Rails-readable ciphertext" unless File.binread(shared_content) == saved
  end
  abort "Rails cannot reopen credentials after a rejected edit" unless reference(shared_content, shared_key).config[:region] == "local"
  File.binwrite(input, changed)
  %w[cancel signal].each do |action|
    mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, action, input)), failure: "editor did not finish successfully", redact: [marker])
  end
  mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "remove")), failure: "edited file is unavailable")
  mix_credentials("edit", dir, env: child_env, failure: "VISUAL or EDITOR")
  abort "A failed edit changed ciphertext" unless File.binread(shared_content) == saved

  # Hold an editor open to prove both lock exclusion between Mix writers and
  # stale snapshot detection after an independent Rails writer replaces it.
  ready = File.join(dir, "ready")
  release_editor = File.join(dir, "continue")
  blocked_env = child_env.merge("EDITOR" => editor(dir, "hold", input, ready, release_editor))
  child = Thread.new do
    mix_credentials("edit", dir, env: blocked_env, failure: "changed on disk", redact: [marker])
  end
  begin
    Timeout.timeout(30) { sleep 0.05 until File.exist?(ready) }
    mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "nothing")), failure: "another credentials operation")
    reference(shared_content, shared_key).write("concurrent: rails\n")
  ensure
    File.write(release_editor, "continue")
    child.join
  end
  abort "Concurrent Rails write lost" unless reference(shared_content, shared_key).read == "concurrent: rails\n"
  abort "Editor temp files leaked" unless Dir.glob(File.join(temp, "ex-credentials-*")).empty?

  # A killed VM cannot run its cleanup handlers. Check that the original stays
  # intact, leftovers are private, and the documented manual recovery works.
  File.unlink(ready)
  File.unlink(release_editor)
  before_kill = File.binread(shared_content)
  Open3.popen3(Harness::ENVIRONMENT.merge(blocked_env), "mix", "credentials.edit", "--root", dir,
    chdir: Harness::ROOT, pgroup: true) do |stdin, _stdout, _stderr, waiter|
    stdin.close
    begin
      Timeout.timeout(30) { sleep 0.05 until File.exist?(ready) }
    ensure
      Process.kill("KILL", -waiter.pid) if waiter.alive?
    end
    abort "Mix edit was not interrupted" unless waiter.value.signaled?
  end
  # A system that puts editor children in their own session may leave the
  # editor running even after the VM is killed. Let it finish without a save.
  File.write(release_editor, "continue")
  abort "Interrupted edit changed ciphertext" unless File.binread(shared_content) == before_kill
  leftovers = Dir.glob(File.join(temp, "ex-credentials-*"))
  abort "Interrupted editor did not leave a recoverable private file" unless leftovers.one?
  private_dir = leftovers.first
  abort "Interrupted editor directory permissions changed" unless File.stat(private_dir).mode & 0o777 == 0o700
  abort "Interrupted editor file permissions changed" unless File.stat(File.join(private_dir, "credentials.yml")).mode & 0o777 == 0o600
  mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "nothing")), failure: "another credentials operation")
  FileUtils.remove_entry_secure(private_dir)
  Dir.rmdir(shared_content + ".lock")
  mix_credentials("edit", dir, env: child_env.merge("EDITOR" => editor(dir, "nothing")))

  residue = Dir.glob(File.join(dir, "**", "{.ex-credentials-*,*.enc.lock}"), File::FNM_DOTMATCH)
  abort "Staging files or lock leaked" unless residue.empty?
end

puts "ActiveSupport #{ActiveSupport::VERSION::STRING}: bidirectional Mix/ActiveSupport workflow and file-safety controls passed"
