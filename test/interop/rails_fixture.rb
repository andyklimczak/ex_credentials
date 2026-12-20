# frozen_string_literal: true

# Exceptions from a reference implementation may include decrypted YAML.
# Ensure stack unwinding still cleans every fixture before printing a fixed error.
at_exit do
  error = $!
  if error && !error.is_a?(SystemExit)
    warn "Unexpected Ruby fixture failure (#{error.class.name})"
    exit! 1
  end
end

require "tmpdir"
require "logger"
require "active_support"
require "active_support/core_ext/hash/keys"
require "active_support/core_ext/object/blank"
require "active_support/encrypted_configuration"

# This test helper only ever creates its own disposable files. It never looks
# for an application's config directory or uses a developer's master key.
module RailsFixture
  YAML_TEXT = <<~YAML
    # Keep this comment when editing.
    region: local
    mail:
      enabled: false
      address: null
      token: "synthetic: café ☕"
    labels: [one, two, {nested: true}]
    enabled: YES
    unicode_keywords:
      long_s_false: falſe
      ligature_off: oﬀ
      long_s_yes: yeſ
      quoted_long_s: 'falſe'
      quoted_ligature: "oﬀ"
      unrelated_ligature: oﬃ
      fullwidth: ｏｆｆ
    folded_strings:
      keyword_first: on

        x
      keyword_last: x

        on
      blank_line: on


        n
      unicode: yeſ

        x
      symbol_like: :label

        continuation
    quoted: 'false'
    scalars:
      number: 1,000
      plus: +
      decimal: -.125
      ratio: 1.e+2
      clock_label: 12:34/status
      date_label: 2026-10-15 backup
      invalid_date: 2026-02-30
      date_without_padding: 2026-2-30
      invalid_leap_day: 2025-02-29
      invalid_timestamp: 2026-01-01T24:01:00Z
      invalid_timestamp_without_zone: 2026-01-32 00:00:00
      invalid_timestamp_mixed_separator: 2026-01-01 \t24:01:00Z
      exponent_literal: '.e+5'
      dot_literal: +.
      y: n
    multiline: |
      first line
      second line
    long: "#{'café' * 80}"
  YAML

  def self.with_credentials(text = YAML_TEXT, raw: false)
    Dir.mktmpdir("ex-credentials-test-") do |dir|
      path = File.join(dir, "credentials.yml.enc")
      key_path = File.join(dir, "master.key")
      File.write(key_path, ActiveSupport::EncryptedFile.generate_key + "\n", perm: 0o600)

      # An empty environment-variable name cannot override the synthetic key.
      config = ActiveSupport::EncryptedConfiguration.new(
        config_path: path, key_path: key_path, env_key: "", raise_if_missing_key: true
      )
      # Some Rails 7 releases parse YAML in EncryptedConfiguration#write.
      # For negative tests, use the same ActiveSupport encrypted file format
      # without that preliminary YAML check.
      writer = if raw
        ActiveSupport::EncryptedFile.new(content_path: path, key_path: key_path, env_key: "", raise_if_missing_key: true)
      else
        config
      end
      writer.write(text)
      yield config, path, key_path
    end
  end
end

if $PROGRAM_NAME == __FILE__
  RailsFixture.with_credentials do |config, _path, _key_path|
    abort "Rails fixture byte mismatch" unless config.read.b == RailsFixture::YAML_TEXT.b
    abort "Rails fixture value mismatch" unless config.dig(:mail, :token) == "synthetic: café ☕"
    abort "Rails fixture boolean mismatch" unless config.dig(:mail, :enabled) == false
    abort "Rails fixture scalar mismatch" unless config.dig(:enabled) == true && config.dig(:quoted) == "false"
    abort "Rails fixture array mismatch" unless config.dig(:labels) == ["one", "two", { nested: true }]
    abort "Rails Unicode keyword resolution mismatch" unless config.dig(:unicode_keywords) == {
      long_s_false: false, ligature_off: false, long_s_yes: true,
      quoted_long_s: "falſe", quoted_ligature: "oﬀ", unrelated_ligature: "oﬃ", fullwidth: "ｏｆｆ"
    }
    abort "Rails folded string resolution mismatch" unless config.dig(:folded_strings) == {
      keyword_first: "on\nx", keyword_last: "x\non", blank_line: "on\n\nn",
      unicode: "yeſ\nx", symbol_like: ":label\ncontinuation"
    }
    abort "Rails scalar resolution mismatch" unless config.dig(:scalars) == {
      number: 1_000, plus: "+", decimal: -0.125, ratio: 100.0,
      clock_label: "12:34/status", date_label: "2026-10-15 backup",
      invalid_date: "2026-02-30", date_without_padding: "2026-2-30", invalid_leap_day: "2025-02-29",
      invalid_timestamp: "2026-01-01T24:01:00Z", invalid_timestamp_without_zone: "2026-01-32 00:00:00",
      invalid_timestamp_mixed_separator: "2026-01-01 \t24:01:00Z",
      exponent_literal: ".e+5", dot_literal: "+.", y: "n"
    }
    puts "ActiveSupport #{ActiveSupport::VERSION::STRING} synthetic fixture passed (Ruby only)"
  end
end
