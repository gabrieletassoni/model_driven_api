module ModelDrivenApi
  class Engine < ::Rails::Engine
    # appending migrations to the main app's ones
    initializer :register_json_api_mime_type do
      Mime::Type.register "application/vnd.api+json", :json_api unless Mime[:json_api]
      ActionDispatch::Request.parameter_parsers[:json_api] =
        ActionDispatch::Request.parameter_parsers[:json]
    end

    # The backend works exclusively in UTC: every thecore app must keep Rails' default
    # `config.time_zone = "UTC"` (and ActiveRecord's default `:utc` storage), so every datetime
    # the API renders is UTC ("...Z") and localization is left entirely to the frontends.
    # Values a model deliberately localizes (e.g. TimeZoneAware's `_server_tz`/`_record_tz`)
    # are the only ones rendered with an offset. This replaces the old global
    # TimeWithZone#as_json -> utc monkey-patch (see config/initializers/time_with_zone.rb for
    # why that was removed). Runs before Rails applies the zone, so a misconfigured app fails
    # at boot instead of silently rendering local times.
    initializer :enforce_utc_time_zone, before: "active_support.initialize_time_zone" do |app|
      db_zone = app.config.active_record.default_timezone if app.config.respond_to?(:active_record)
      ModelDrivenApi.enforce_utc!(app.config.time_zone, db_zone)
    end

    # The Session mode (ADR 0009): a configuration that is refused stops the boot.
    initializer :enforce_session_mode do
      Api::BrowserSession.enforce_configuration!
    end

    # Says at every server boot when raw/sql runs without the thecore_raw role (host ADR 0048 §9,
    # private ticket 6093). Only for `rails server`: rake tasks such as assets:precompile in an image build
    # have no database to ask.
    config.after_initialize do
      RawSqlGrants.report_at_boot if defined?(::Rails::Server)
    end

    # The WebSocket (thecore_backend_commons' ApplicationCable::Connection) verifies JWTs through
    # ThecoreBackendCommons.jwt_decoder (thecore ADR 0014 kind B, thecore_backend_commons#12): we
    # register ours, so it refuses a token a newer login invalidated (UsedToken, single session)
    # and accepts one signed with SECRET_KEY_BASE_PREVIOUS inside its window, exactly as REST does.
    initializer :register_jwt_decoder do
      ThecoreBackendCommons.jwt_decoder = ->(token) { JsonWebToken.decode(token) }
    end

    initializer :append_migrations do |app|
      unless app.root.to_s == root.to_s
        config.paths["db/migrate"].expanded.each do |expanded_path|
          app.config.paths["db/migrate"] << expanded_path
        end
      end
    end

    # This gem's own concerns on the classes it extends (MDA-133, MDA-143).
    # From to_prepare, at boot and after every development code reload, which rebuilds these classes
    # without what is included into them (#42). Registered after thecore_backend_commons'
    # default modules: loading a model before every gem's defaults are registered would change its
    # json_attrs. Keep it the last initializer: the ones declared after it would wait for it too.
    initializer "model_driven_api.model_concerns", after: "thecore_backend_commons.default_modules" do |app|
      require "concerns/model_driven_api_application_record"
      require "concerns/model_driven_api_user"
      require "concerns/model_driven_api_role"
      require "concerns/model_driven_api_push_subscriber"
      require "concerns/model_driven_api_push_message"

      app.config.to_prepare do
        # Fixes: https://stackoverflow.com/a/76781489
        ApplicationRecord.include ModelDrivenApiApplicationRecord
        User.include ModelDrivenApiUser
        Role.include ModelDrivenApiRole
        PushSubscriber.include ModelDrivenApiPushSubscriber
        PushMessage.include ModelDrivenApiPushMessage
      end
    end
  end
end
