# Configure Rails Environment
ENV["RAILS_ENV"] = "test"
# thecore_background_jobs' first-boot Redis import runs at boot whenever REDIS_URL is set: the suite
# never sees a Redis (none on the ATOM CI line).
ENV.delete("REDIS_URL")
# JWTs are signed with SECRET_KEY_BASE (no credentials in the Dummy app): a run without one gets a
# fixed throwaway key.
ENV["SECRET_KEY_BASE"] ||= "a" * 64

require_relative "dummy/config/environment"
require "rails/test_help"
require "minitest/mock"
require "bcrypt"
require_relative "support/junit_report"

ActiveRecord::Schema.verbose = false
load File.expand_path("dummy/db/schema.rb", __dir__)

Dir[File.expand_path("support/**/*.rb", __dir__)].sort.each { |f| require f }

# thecore_auth_commons' CanCanCan concern builds abilities from Permission rows, empty here: every
# test user may do everything, unless a test defines its own Ability rules (record-level tests).
Ability.define_method(:initialize) do |user|
  return unless user

  can :manage, :all
end

class ActiveSupport::TestCase
  include TestRecords
  include EnvHelpers
end

class ActionDispatch::IntegrationTest
  include AuthHelpers
end
