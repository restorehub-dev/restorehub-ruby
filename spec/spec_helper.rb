# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "restorehub"
require_relative "support/stub_http"

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.include StubHTTP
end
