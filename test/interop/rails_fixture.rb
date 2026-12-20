# frozen_string_literal: true

require "tmpdir"
require "logger"
require "active_support"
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
    labels: [one, two]
  YAML

  def self.with_credentials
    Dir.mktmpdir("ex-credentials-test-") do |dir|
      path = File.join(dir, "credentials.yml.enc")
      key_path = File.join(dir, "master.key")
      File.write(key_path, ActiveSupport::EncryptedFile.generate_key + "\n", perm: 0o600)

      # An empty environment-variable name cannot override the synthetic key.
      config = ActiveSupport::EncryptedConfiguration.new(
        config_path: path, key_path: key_path, env_key: "", raise_if_missing_key: true
      )
      config.write(YAML_TEXT)
      yield config, path, key_path
    end
  end
end

if $PROGRAM_NAME == __FILE__
  RailsFixture.with_credentials do |config, _path, _key_path|
    abort "Rails fixture byte mismatch" unless config.read.b == RailsFixture::YAML_TEXT.b
    abort "Rails fixture value mismatch" unless config.dig(:mail, :token) == "synthetic: café ☕"
    abort "Rails fixture boolean mismatch" unless config.dig(:mail, :enabled) == false
    puts "ActiveSupport #{ActiveSupport::VERSION::STRING} synthetic fixture passed (Ruby only)"
  end
end
