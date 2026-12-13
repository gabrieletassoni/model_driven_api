# CORS for the API (MDA-134, #26): only the paths a browser frontend on another origin calls (the API,
# Action Cable, and the Active Storage blobs the MyTask frontends fetch() for downloads), from the
# origins in CORS_ORIGINS (comma-separated `scheme://host[:port]`, read on each request; unset or `*`:
# any origin). No credentials: a browser sends no cookies cross-origin. A host that needs more adds
# its own Rack::Cors rules.
Rails.application.config.middleware.insert_before 0, Rack::Cors do
  root = ENV.fetch("RAILS_RELATIVE_URL_ROOT", "").chomp("/")
  allow do
    origins { |source, _env| ModelDrivenApi.cors_origin_allowed?(source) }
    ModelDrivenApi::CORS_PATHS.each do |path|
      resource "#{root}#{path}",
        headers: %w[accept app authorization cache-control client-security-token content-type dnt enc-data if-modified-since keep-alive lang origin session-id token user-agent user-data x-requested-with],
        methods: [:get, :post, :put, :patch, :delete, :options, :head],
        expose: %w[authorization content-length token],
        max_age: 600
    end
  end
end
