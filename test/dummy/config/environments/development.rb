# frozen_string_literal: true

# environments/test.rb with code reloading. Only the reload test (MDA-143) boots it, in a child process.
Rails.application.configure do
  config.enable_reloading = true
  config.eager_load = false
  config.public_file_server.enabled = true
  config.consider_all_requests_local = true
  config.action_controller.perform_caching = false
  config.cache_store = :null_store
  config.action_dispatch.show_exceptions = false
  config.action_controller.allow_forgery_protection = false
  config.active_support.deprecation = :stderr
  config.active_record.migration_error = :page_load
  config.hosts = []
  # thecore_backend_commons adds has_many_attached to every model at boot (config/storage.yml).
  config.active_storage.service = :test
end
