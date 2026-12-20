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

# Rails uses the three raw Unicode line breaks as syntax; yamerl can give
# a different value depending on the scalar style. Refuse the raw form,
# retain authenticated bytes, and verify that escaped values still agree.
unicode = "one: alpha\u2028two: beta\u2029three: gamma\u0085quoted: \"left\u2028  right\"\nblock: |\u2029  first\u2029  second\u2029escaped: \"left\\x7fright\"\n"
RailsFixture.with_credentials(unicode) do |config, path, key_path|
  expected = { one: "alpha", two: "beta", three: "gamma", quoted: "left\u2028right",
    block: "first\u2029second\u2029", escaped: "left\u007fright" }
  abort "Rails Unicode break handling differs" unless config.config == expected
  check(path, key_path, "unsupported_yaml_bytes", unicode.b)
end

escaped = "one: alpha\ntwo: beta\nthree: gamma\nquoted: \"left\\Lright\"\nblock: \"first\\Psecond\\P\"\nescaped: \"left\\x7fright\"\nnel: \"left\\Nright\"\nemoji: \"\\U0001F603\"\n"
RailsFixture.with_credentials(escaped) do |config, path, key_path|
  expected = { one: "alpha", two: "beta", three: "gamma", quoted: "left\u2028right",
    block: "first\u2029second\u2029", escaped: "left\u007fright", nel: "left\u0085right", emoji: "😃" }
  abort "Rails escaped Unicode handling differs" unless config.config == expected
  check(path, key_path, "escaped_unicode", escaped.b)
end

syntax_cases = {
  "%YAML 1.3\n---\nvalid: looking\n" => "invalid_yaml",
  "token: \"left\\qright\"\n" => "invalid_yaml",
  "%YAML 1.1\n%YAML 1.2\n---\ntoken: value\n" => "unsupported_yaml",
  "%YAML 1.1\ntoken: value\n" => "unsupported_yaml",
  "token: %word\n" => "invalid_yaml",
  "x: {a:}" => "invalid_yaml",
  "x: [a:]" => "invalid_yaml",
  "x: [a:?]" => "invalid_yaml",
  "x: {a:?}" => "invalid_yaml",
  "x: [a:?word]" => "invalid_yaml",
  "x: {\"a\"\n  :}" => "unsupported_yaml",
  "x: {a\n  : value}" => "unsupported_yaml",
  "x: {a: ? b}" => "unsupported_yaml",
  "x: {a: [] ? b}" => "unsupported_yaml",
  "x: [a: ? b]" => "unsupported_yaml",
  "x: {a: null,\n  b: ? c: value}" => "unsupported_yaml",
  "\uFEFF---\nport: 443\n" => "invalid_yaml",
  "\uFEFF---\r\nport: 443\r\n" => "invalid_yaml",
  "...\nport: 443\n" => "invalid_yaml",
  "\uFEFF...\r\nport: 443\r\n" => "invalid_yaml",
  "\uFEFF# comment\r\n...\t# ends nothing\r\nport: 443\r\n" => "invalid_yaml",
  "# comment\n\uFEFF\n...\nport: 443\n" => "invalid_yaml",
  "..." => "invalid_yaml",
  "x: | +\n  hello\n" => "invalid_yaml",
  "x: |2 -\n  hello\n" => "invalid_yaml",
  "x:\n  -\titem\n" => "invalid_yaml",
  "x:\n  - \titem\n" => "invalid_yaml",
  "?\ta\n: b\n" => "invalid_yaml",
  "? key\n:\tvalue\n" => "invalid_yaml",
  "? key\n: \tvalue\n" => "invalid_yaml",
  "outer:\n  ? \"key\"\n  : \tvalue\n" => "invalid_yaml",
  "?\na\n: b\n" => "invalid_yaml",
  "?\n\"a\"\n: b\n" => "invalid_yaml",
  "first:\nvalue\nsecond: ok\n" => "invalid_yaml",
  "first:\n\"value\"\nsecond: ok\n" => "invalid_yaml",
  "outer:\n  first:\n  'value'\n  second: ok\n" => "invalid_yaml",
  "first:\n[]\nsecond: ok\n" => "invalid_yaml",
  "first:\n{}\nsecond: ok\n" => "invalid_yaml",
  "first:\n!!str value\nsecond: ok\n" => "invalid_yaml",
  "first:\n  -\n  value\nsecond: ok\n" => "invalid_yaml",
  "first:\n  -\n  []\nsecond: ok\n" => "invalid_yaml",
  "first:\n  - value\n  stray: ok\nsecond: ok\n" => "invalid_yaml",
  "? \"outer\"\n  ? stray\nlast: ok\n" => "invalid_yaml",
  "? key\n:[value]\n" => "invalid_yaml",
  "? \"key\"\n:[value]\n" => "invalid_yaml",
  "x: [!!str ?word]" => "unsupported_yaml",
  "x: [!!str]" => "unsupported_yaml",
  "x: !<tag:yaml.org,2002:str>word" => "unsupported_yaml",
  "x: {a:, b: 1}" => "invalid_yaml",
  "x: {a:[]}" => "invalid_yaml",
  "\uFEFF# comment\r\nx: {é:}\r\n" => "invalid_yaml",
  "token: |\n  \t\n" => "unsupported_yaml",
  "token: \"\\uD83D\\uDE03\"\n" => "invalid_yaml",
  "token: \"\\U0000D83D\\U0000DE03\"\n" => "invalid_yaml",
  "\uFEFF\ttoken: value\n" => "unsupported_yaml",
  "token: \"left\u007fright\"\n" => "invalid_yaml",
  "token: \"left\u0080right\"\n" => "invalid_yaml"
}
syntax_cases.each do |text, kind|
  RailsFixture.with_credentials(text, raw: true) do |config, path, key_path|
    rejected = begin
      config.config
      false
    rescue StandardError => error
      error.is_a?(Psych::SyntaxError) || error.class.name == "ActiveSupport::EncryptedConfiguration::InvalidContentError"
    end
    abort "Expected Rails to reject invalid YAML syntax" unless rejected
    check(path, key_path, kind)
  end
end

flow = <<~YAML
  spaced: {a: }
  inline_list: [a: ]
  quoted: {"a":}
  quoted_list: ["a":[]]
  omitted: {a, b}
  null_pair: {a: , b: c}
  question_value: {a: "? b", plain: z ? b}
  question_key: {"? b": c}
  text: "{a:}"
  questions: ["a:?", https://example.invalid/path?q=1, a?b]
  block_text: a:?b
  next_line: {"a":
    value}
  omitted_next_line: {"a"
    }
  tagged: [!!str "", !!str false]
  off_line:
    plain:
      value
    quoted:
      "value"
    list:
    - value
    "-after_list": ok
    indented_list:
      - value
    -after_indented: ok
    literal:
    |
      value
    flow:
      [value]
    omitted:
    dashed:
      -
        value
      - nested: value
      -
      - end
    tail: ok
  ? block_key
  : [value]
  ? omitted_explicit
  ? following_explicit
  : value
YAML
RailsFixture.with_credentials(flow) do |config, path, key_path|
  expected = {spaced: {a: nil}, inline_list: [{a: nil}], quoted: {a: nil},
    quoted_list: [{a: []}], omitted: {a: nil, b: nil}, null_pair: {a: nil, b: "c"},
    question_value: {a: "? b", plain: "z ? b"}, question_key: {:"? b" => "c"}, text: "{a:}",
    questions: ["a:?", "https://example.invalid/path?q=1", "a?b"], block_text: "a:?b",
    next_line: {a: "value"}, omitted_next_line: {a: nil}, tagged: ["", "false"], block_key: ["value"],
    omitted_explicit: nil, following_explicit: "value",
    off_line: {plain: "value", quoted: "value", list: ["value"], :"-after_list" => "ok",
      indented_list: ["value"], :"-after_indented" => "ok", literal: "value\n", flow: ["value"], omitted: nil,
      dashed: ["value", {nested: "value"}, nil, "end"], tail: "ok"}}
  abort "Rails flow mapping controls differ" unless config.config == expected
  check(path, key_path, "flow_separators", flow.b)
end

# Some Rails versions load a nil key; newer ones reject it. Neither is
# a string-key mapping, and the missing node must not silently disappear.
["a:\n?\nb: c\n", "a:\n?\n", "a:\n?\n: c\n"].zip([
  {a: nil, nil => nil, b: "c"}, {a: nil, nil => nil}, {a: nil, nil => "c"}
]).each do |text, legacy|
  RailsFixture.with_credentials(text, raw: true) do |config, path, key_path|
    invalid_key = defined?(ActiveSupport::EncryptedConfiguration::InvalidKeyError)
    outcome = begin
      config.config == legacy ? :nil_key : :unexpected
    rescue StandardError => error
      abort "Unexpected Rails error for omitted key" unless invalid_key && error.is_a?(ActiveSupport::EncryptedConfiguration::InvalidKeyError)
      :invalid_key
    end
    abort "Unexpected Rails behavior for omitted key" unless outcome == (invalid_key ? :invalid_key : :nil_key)
    check(path, key_path, "unsupported_yaml_bytes", text.b)
  end
end

explicit_keys = "? \"\"\n: shown\n?\n  identifier\n: shown\n?\n|\n  literal\n: shown\n"
RailsFixture.with_credentials(explicit_keys) do |config, path, key_path|
  abort "Rails explicit string key controls differ" unless config.config == {:"" => "shown", identifier: "shown", :"literal\n" => "shown"}
  check(path, key_path, "explicit_string_keys", explicit_keys.b)
end

header_and_tabs = "keep: |+ # note\n  first\nstrip: !!str |2-\n  second\ncomment: |# note\n  third\nitems:\n  - left\tright\nvalue:\tshown\n? key\n: value\n? tab_value\n: left\tright\n"
RailsFixture.with_credentials(header_and_tabs) do |config, path, key_path|
  expected = {keep: "first\n", strip: "second", comment: "third\n", items: ["left\tright"],
    value: "shown", key: "value", tab_value: "left\tright"}
  abort "Rails literal header or tab controls differ" unless config.config == expected
  check(path, key_path, "literal_header_and_tabs", header_and_tabs.b)
end

# Psych treats this inline form as a mapping key, not a document marker.
RailsFixture.with_credentials("\uFEFF--- {port: 443}") do |config, path, key_path|
  abort "Rails same-line BOM interpretation differs" unless config.config == {:"--- {port" => "443}"}
  check(path, key_path, "invalid_yaml")
end

bom_controls = ["\uFEFFport: 443\n", "\uFEFF# comment\n---\nport: 443\n", "\uFEFF\n---\nport: 443\n", "---\nport: 443\n"]
bom_controls.each do |text|
  RailsFixture.with_credentials(text) do |config, path, key_path|
    abort "Rails BOM control differs" unless config.config == {port: 443}
    check(path, key_path, "bom_control", text.b)
  end
end

document_end = "# ... in a comment\n---\nport: 443\n\"...\": label\nnotes: |\n  ...\n...\n"
RailsFixture.with_credentials(document_end) do |config, path, key_path|
  abort "Rails trailing document marker control differs" unless config.config == {port: 443, :"..." => "label", notes: "...\n"}
  check(path, key_path, "trailing_document_end", document_end.b)
end

dash_key = "items:\n- one\n-next: ok\n"
RailsFixture.with_credentials(dash_key) do |config, path, key_path|
  abort "Rails indentless list control differs" unless config.config == {items: ["one"], :"-next" => "ok"}
  check(path, key_path, "invalid_yaml")
end

# Preserve exact Rails behavior on the reference side while refusing syntax
# that the pure scanner can read differently. Authenticate raw bytes as-is.
{
  "token: >+\n  hello\n" => "hello\n",
  "token: >2-\n    first\n  second\n" => "  first\nsecond",
  "token:\n  -" => [nil],
  "token: [?word]\n" => [{word: nil}],
  "token: {?word: value}\n" => {word: "value"},
  "token: {? explicit\n  : value}\n" => {explicit: "value"},
  "token: {? explicit: value}\n" => {explicit: "value"},
  "token: {a: , ? b: c}\n" => {a: nil, b: "c"},
  "token: [? explicit: value]\n" => [{explicit: "value"}],
  "token: [!!str :word]\n" => [{:"" => "word"}],
  "%YAML 1.2\n---\ntoken: value\n" => "value"
}.each do |text, expected|
  RailsFixture.with_credentials(text) do |config, path, key_path|
    abort "Unexpected Rails interpretation of unsupported YAML" unless config.config.fetch(:token) == expected
    check(path, key_path, "unsupported_yaml_bytes", text.b)
  end
end

# Psych's line-oriented regexes can resolve a short folded plain scalar to a
# keyword even when it has other text. Refuse those ambiguous forms.
{"yeſ\n\n  n" => true, "on\n\n  n" => true, "oﬀ\n\n  n" => false, "n\n\n  oﬀ" => false, "y\n\n  no" => false}.each do |scalar, expected|
  RailsFixture.with_credentials("token: #{scalar}\n") do |config, path, key_path|
    abort "Unexpected Psych folded keyword interpretation" unless config.config.fetch(:token) == expected
    check(path, key_path, "unsupported_yaml")
  end
end

# Psych treats a signed exponent after a bare dot as a malformed float,
# not a string. This is a valid encrypted String but not loadable Rails YAML.
%w[.e+5 +.e-4 -.E+2].each do |scalar|
  RailsFixture.with_credentials("token: #{scalar}\n", raw: true) do |config, path, key_path|
    begin
      config.config
      abort "Rails unexpectedly accepted the malformed float"
    rescue ArgumentError
      check(path, key_path, "unsupported_yaml")
    end
  end
end

%w[0x_ 0b_ +0b__ -0x, +0_].each do |scalar|
  RailsFixture.with_credentials("token: #{scalar}\n", raw: true) do |config, path, key_path|
    outcome = begin
      config.config.fetch(:token)
    rescue ArgumentError
      :integer_conversion_failed
    end
    expected = if Gem::Version.new(Psych::VERSION) < Gem::Version.new("5.2.0")
      scalar == "+0_" ? 0 : :integer_conversion_failed
    else
      scalar
    end
    abort "Unexpected Psych interpretation of legacy integer spelling" unless outcome == expected
    check(path, key_path, "unsupported_yaml")
  end
end

{
  "2026-10-15" => Date,
  "2024-02-29" => Date,
  "2026-02-30T00:00:00Z" => Time,
  "2026-01-01T00:00:00+1" => Time,
  "2026-01-01\t00:00:00Z" => NoMethodError
}.each do |scalar, expected|
  RailsFixture.with_credentials("token: #{scalar}\n", raw: true) do |config, path, key_path|
    actual = begin
      config.config.fetch(:token).class
    rescue NoMethodError => error
      error.class
    end
    abort "Unexpected Psych date/time interpretation" unless actual == expected
    check(path, key_path, "unsupported_yaml")
  end
end

{
  "secret: [broken" => "invalid_yaml",
  "[array, root]" => "unsupported_yaml",
  "secret: !ruby/object:Example {}" => "unsupported_yaml",
  "secret: !!binary YQ==" => "unsupported_yaml",
  "secret: 12:34" => "unsupported_yaml",
  "secret: \xff".b => "invalid_yaml",
  "secret: &value 1\ncopy: *value" => "unsupported_yaml",
  "secret: &value []\n" => "unsupported_yaml",
  "secret: ! false\n" => "unsupported_yaml",
  "secret: !\n" => "unsupported_yaml",
  "same: 1\nsame: 2" => "unsupported_yaml",
  "single: 1\n---\nsecond: 2" => "unsupported_yaml",
  { "secret" => "not a serialized String" } => "unsupported_payload"
}.each do |text, kind|
  RailsFixture.with_credentials(text, raw: true) { |_config, path, key_path| check(path, key_path, kind) }
end

puts "ActiveSupport #{ActiveSupport::VERSION::STRING} / Psych #{Psych::VERSION}: Rails-to-Elixir reads and negative controls passed"
