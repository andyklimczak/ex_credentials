# frozen_string_literal: true

require_relative "rails_fixture"
require "open3"
require "digest"
require "rbconfig"
require "shellwords"
require "timeout"

module Harness
  ROOT = File.expand_path("../..", __dir__)
  ENVIRONMENT = {
    "RAILS_MASTER_KEY" => nil,
    "EX_CREDENTIALS_MASTER_KEY" => nil,
    "RAILS_ENV" => nil,
    "RACK_ENV" => nil,
    "VISUAL" => nil,
    "EDITOR" => nil,
    "MIX_ENV" => "test"
  }.freeze

  def run!(*args, input: "", directory: ROOT, env: {}, failure: nil, redact: [])
    out, err, status = Timeout.timeout(120) do
      Open3.capture3(ENVIRONMENT.merge(env), *args, stdin_data: input, binmode: true, chdir: directory)
    end
    # Do not print command arguments, child diagnostics, YAML or key bytes.
    abort "Interop command exposed a protected value" if redact.any? { |marker| out.include?(marker) || err.include?(marker) }
    if failure
      abort "Expected controlled failure from #{args[0]} #{args[1]}" if status.success? || !(out + err).include?(failure)
    else
      abort "Interop command failed: #{args[0]} #{args[1]} (#{status.exitstatus})" unless status.success?
    end
    out
  rescue Timeout::Error
    abort "Interop subprocess timed out"
  end

  def check(path, key_path, kind, input = "", env: {})
    run!("mix", "run", "test/interop/read_rails_helper.exs", path, key_path, kind,
      input: Digest::SHA256.hexdigest(input), env: env)
  end

  def mix_credentials(command, root, *args, **opts)
    run!("mix", "credentials.#{command}", "--root", root, *args, **opts)
  end

  def reference(path, key_path, env_key: "")
    ActiveSupport::EncryptedConfiguration.new(
      config_path: path, key_path: key_path, env_key: env_key, raise_if_missing_key: true
    )
  end

  # The script path has spaces; every Elixir invocation must parse an editor
  # command with arguments, including the quoted argument containing spaces.
  def editor(dir, action, *args)
    script = File.join(dir, "synthetic editor.rb")
    File.write(script, <<~'RUBY')
      action, option, *args, path = ARGV
      exit 9 unless option == "wait for exit"
      exit 14 if ENV.key?("EX_CREDENTIALS_MASTER_KEY") || ENV.key?("RAILS_MASTER_KEY")
      exit 10 unless File.stat(path).mode & 0o777 == 0o600
      exit 11 unless ENV["RAILS_CLI_EDITOR"] || File.stat(File.dirname(path)).mode & 0o777 == 0o700
      case action
      when "nothing" then nil
      when "write" then File.binwrite(path, File.binread(args.fetch(0)))
      when "replace"
        new_path = path + ".new"
        File.open(new_path, File::WRONLY | File::CREAT | File::EXCL, 0o600) { |f| f.binmode; f.write(File.binread(args.fetch(0))) }
        File.rename(new_path, path)
      when "cancel"
        File.binwrite(path, File.binread(args.fetch(0)))
        exit 130
      when "signal"
        File.binwrite(path, File.binread(args.fetch(0)))
        Process.kill("TERM", Process.pid)
        sleep 1
        exit 2
      when "remove" then File.unlink(path)
      when "hold"
        File.binwrite(path, File.binread(args.fetch(0)))
        File.write(args.fetch(1), "ready")
        600.times do
          break if File.exist?(args.fetch(2))
          sleep 0.05
        end
        exit 12 unless File.exist?(args.fetch(2))
      else exit 13
      end
    RUBY
    Shellwords.join([RbConfig.ruby, script, action, "wait for exit", *args])
  end
end

include Harness
