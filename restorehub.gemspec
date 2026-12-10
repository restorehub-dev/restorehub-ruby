# frozen_string_literal: true

require_relative "lib/restorehub/version"

Gem::Specification.new do |spec|
  spec.name = "restorehub"
  spec.version = Restorehub::VERSION
  spec.authors = ["Restore Hub"]
  spec.email = ["support@restorehub.net"]
  spec.summary = "Official Ruby client for the Restore Hub API"
  spec.description = "Discord verification, member restore and server backup API client " \
                     "with retries, pagination, typed errors and webhook verification."
  spec.homepage = "https://github.com/restorehub-dev/restorehub-ruby"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1"
  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "documentation_uri" => "https://restorehub.net/docs",
    "rubygems_mfa_required" => "true"
  }
  spec.files = Dir["lib/**/*.rb", "README.md", "LICENSE", "CHANGELOG.md"]
  spec.require_paths = ["lib"]
end
