# frozen_string_literal: true

require "rspec/core/rake_task"
require "rubocop/rake_task"

RSpec::Core::RakeTask.new(:spec)
RuboCop::RakeTask.new

desc "Regenerate lib/restorehub/generated.rb from openapi/openapi.json"
task(:generate) { ruby "script/generate" }

task default: %i[spec rubocop]
