# frozen_string_literal: true

require_relative "harness"
require "rails/version"

Dir.mktmpdir("ex-credentials-rails-cli-") do |dir|
  FileUtils.mkdir_p([File.join(dir, "bin"), File.join(dir, "config/environments"), File.join(dir, "config/credentials")])
  File.write(File.join(dir, "bin/rails"), <<~RUBY)
    APP_PATH = File.expand_path("../config/application", __dir__)
    require "rails/commands"
  RUBY
  File.write(File.join(dir, "config/application.rb"), <<~RUBY)
    require "rails"
    module DisposableInterop
      class Application < Rails::Application
        config.root = File.expand_path("..", __dir__)
      end
    end
  RUBY
  File.write(File.join(dir, "config/environments/development.rb"), "# synthetic app\n")

  def rails_cmd(dir, operation, *args, **opts)
    run!(RbConfig.ruby, "bin/rails", "credentials:#{operation}", *args, directory: dir, **opts)
  end

  path = File.join(dir, "config/credentials.yml.enc")
  key_path = File.join(dir, "config/master.key")
  env_path = File.join(dir, "config/credentials/development.yml.enc")
  env_key = File.join(dir, "config/credentials/development.key")
  initial = "# Empty Mix-authored credentials.\n{}\n"
  mix_credentials("init", dir)
  # Rails CLI ordinarily appends a newline, so these fixtures all end in LF.
  file = File.join(dir, "synthetic-input")
  File.binwrite(file, initial)
  mix_credentials("edit", dir, env: { "EDITOR" => editor(dir, "write", file) })
  rails_shared = rails_cmd(dir, "show", "-e", "development")
  abort "Rails CLI fallback did not read the Mix-authored file" unless rails_shared == initial.b
  abort "Mix fallback disagrees with Rails CLI" unless mix_credentials("show", dir, "-e", "development") == rails_shared

  # File and key selection are independent. A development file first uses the
  # shared key; once the development key is present, both use that key instead.
  File.binwrite(file, RailsFixture::YAML_TEXT.b)
  reference(env_path, key_path).write(RailsFixture::YAML_TEXT)
  rails_env = rails_cmd(dir, "show", "--environment", "development")
  abort "Rails CLI did not use the shared key fallback" unless rails_env == RailsFixture::YAML_TEXT.b
  abort "Mix shared key fallback disagrees with Rails CLI" unless mix_credentials("show", dir, "-e", "development") == rails_env

  File.write(env_key, ActiveSupport::EncryptedFile.generate_key, perm: 0o600)
  independent = (RailsFixture::YAML_TEXT + "# independent environment key\n").b
  reference(env_path, env_key).write(independent)
  abort "Rails CLI did not select environment key" unless rails_cmd(dir, "show", "-e", "development") == independent
  abort "Mix did not select environment key" unless mix_credentials("show", dir, "-e", "development") == independent

  # Rails can consume the explicitly set Rails env var in normal deployments.
  key_hex = File.binread(env_key)
  File.binwrite(env_key, ActiveSupport::EncryptedFile.generate_key)
  abort "Rails env override failed" unless rails_cmd(dir, "show", "-e", "development", env: { "RAILS_MASTER_KEY" => key_hex }) == independent
  abort "Mix env override failed" unless mix_credentials("show", dir, "-e", "development", env: { "EX_CREDENTIALS_MASTER_KEY" => key_hex }) == independent
  mix_credentials("validate", dir, "-e", "development", failure: "could not be authenticated", redact: [key_hex])
  File.binwrite(env_key, key_hex)

  # Edit with the real Rails CLI, read and edit from Mix, then reopen in Rails.
  edited_by_rails = (RailsFixture::YAML_TEXT + "# edited by Rails CLI ☕\n").b
  File.binwrite(file, edited_by_rails)
  rails_cmd(dir, "edit", "--environment", "development", env: { "EDITOR" => editor(dir, "write", file), "RAILS_CLI_EDITOR" => "1" })
  check(env_path, env_key, "rich", edited_by_rails)
  edited_by_mix = (RailsFixture::YAML_TEXT + "# edited again with Mix\n").b
  File.binwrite(file, edited_by_mix)
  mix_credentials("edit", dir, "-e", "development", env: { "EDITOR" => editor(dir, "write", file) })
  abort "Rails CLI cannot reopen the Mix edit" unless rails_cmd(dir, "show", "-e", "development") == edited_by_mix
  abort "Explicit writes changed shared credentials" unless reference(path, key_path).read.b == initial.b
end

puts "Rails #{Rails::VERSION::STRING}: credentials CLI, environment fallback and bidirectional edits passed"
