# frozen_string_literal: true

# Test knob for MDA-134: a host may set its own Active Storage routes prefix in a config initializer,
# as thecore_backend_commons does (RAILS_RELATIVE_URL_ROOT, "" here). This one loads after the engines'
# initializers, like a host's would. Only the CORS test that boots the Dummy app in a child process sets it.
if ENV.key?('DUMMY_ACTIVE_STORAGE_ROUTES_PREFIX')
  Rails.application.config.active_storage.routes_prefix = ENV['DUMMY_ACTIVE_STORAGE_ROUTES_PREFIX']
end
