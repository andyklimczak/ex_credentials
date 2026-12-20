# frozen_string_literal: true

require_relative "harness"

RailsFixture.with_credentials do |config, path, key_path|
  raw = config.read.b
  abort "Rails reference bytes differ" unless raw == RailsFixture::YAML_TEXT.b
  check(path, key_path, "rich", raw)

  RailsFixture.with_credentials(raw) do |binary_config, binary_path, binary_key_path|
    check(binary_path, binary_key_path, "rich", binary_config.read.b)
  end

  encrypted = File.binread(path)
  File.binwrite(path, encrypted.sub(/\A./) { |first| first == "A" ? "B" : "A" })
  check(path, key_path, "authentication_failed")
  File.binwrite(path, encrypted.byteslice(0, 12))
  check(path, key_path, "invalid_message")
  File.binwrite(path, encrypted)

  File.binwrite(key_path, ActiveSupport::EncryptedFile.generate_key)
  check(path, key_path, "authentication_failed")
  File.unlink(key_path)
  check(path, key_path, "missing_key")
end

["", "".b, "# Comment only\n", "---\n", "{}\n"].each do |text|
  RailsFixture.with_credentials(text) do |config, path, key_path|
    abort "Rails reference expected empty config" unless config.config.empty?
    check(path, key_path, "empty")
  end
end

{
  "secret: [broken" => "invalid_yaml",
  "[array, root]" => "unsupported_yaml",
  "secret: !ruby/object:Example {}" => "unsupported_yaml",
  "secret: !!binary YQ==" => "unsupported_yaml",
  "secret: 2026-10-15" => "unsupported_yaml",
  "secret: 12:34" => "unsupported_yaml",
  "secret: \xff".b => "invalid_yaml",
  "secret: &value 1\ncopy: *value" => "unsupported_yaml",
  "same: 1\nsame: 2" => "unsupported_yaml",
  "single: 1\n---\nsecond: 2" => "unsupported_yaml",
  { "secret" => "not a serialized String" } => "unsupported_payload"
}.each do |text, kind|
  RailsFixture.with_credentials(text, raw: true) { |_config, path, key_path| check(path, key_path, kind) }
end

puts "ActiveSupport #{ActiveSupport::VERSION::STRING}: Rails-to-Elixir reads and negative controls passed"
