# CORS for the API (MDA-134, #26, #38): only the paths a browser frontend on another origin calls (the
# API, Action Cable, and the Active Storage blobs the MyApp frontends fetch() for downloads, under the
# host's config.active_storage.routes_prefix), from the origins in CORS_ORIGINS (comma-separated
# `scheme://host[:port]`, read on each request; unset or `*`: any origin). Credentials, and the CSRF header
# that goes with them, only in cookie mode (Api::BrowserSession, ADR 0009), whose boot requires exact
# origins: in legacy mode a browser sends no cookies cross-origin. A host that needs more adds its own
# Rack::Cors rules.
#
# Rack::Cors evaluates this block when Rails builds the middleware stack, after every engine's and the
# host's config/initializers: the routes_prefix thecore_backend_commons (or the host) sets there is
# already in place. A prefix set later (after_initialize) is not seen.
Rails.application.config.middleware.insert_before 0, Rack::Cors do
  paths = ModelDrivenApi.cors_paths(root: ENV.fetch("RAILS_RELATIVE_URL_ROOT", ""),
                                    active_storage_prefix: Rails.application.config.active_storage.routes_prefix)
  cookie_mode = Api::BrowserSession.cookie_mode?
  csrf_header = cookie_mode ? [Api::BrowserSession::CSRF_HEADER] : []
  allow do
    origins { |source, _env| ModelDrivenApi.cors_origin_allowed?(source) }
    paths.each do |path|
      resource path,
        headers: %w[accept app authorization cache-control client-security-token content-type dnt enc-data if-modified-since keep-alive lang origin session-id token user-agent user-data x-requested-with] + csrf_header,
        methods: [:get, :post, :put, :patch, :delete, :options, :head],
        expose: %w[authorization content-length token],
        max_age: 600,
        credentials: cookie_mode
    end
  end
end
