require "bundler/setup"

require "bundler/gem_tasks"
require "rake/testtask"

# The ATOM CI line's test job runs `rake test` from the ATOM's root (thecore ADR 0011).
Rake::TestTask.new(:test) do |t|
  t.libs << "test"
  t.pattern = "test/**/*_test.rb"
  t.verbose = false
  t.warning = false
end

task default: :test
