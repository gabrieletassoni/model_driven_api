# frozen_string_literal: true

module Api
  # How browsers hold a User's session on this installation: the Session mode (ADR 0009), from
  # THECORE_SESSION_MODE. In `legacy`, the default, the frontend stores the token itself and nothing here
  # applies. In `cookie` the backend keeps the JWT in a cookie scripts cannot read, and neither the
  # login nor an authenticated answer gives it to a browser. A browser is a request with an Origin: other
  # clients keep the Token header and Authorization: Bearer in either mode.
  module BrowserSession
    MODES = %w[legacy cookie].freeze
    # The __Host- prefix makes the browser itself refuse the cookie unless it is Secure, host-only and on
    # the path /: a sibling subdomain cannot plant one of its own.
    COOKIE_NAME = '__Host-thecore_session'
    # A page on another origin can send it only after a CORS preflight, which CORS_ORIGINS answers.
    CSRF_HEADER = 'X-Thecore-CSRF'

    class << self
      # Called at boot (ModelDrivenApi::Engine): a mode nobody knows, or cookie mode open to any origin,
      # stops it rather than running less protected than the installation asked for.
      def enforce_configuration!
        unless MODES.include?(mode)
          raise ArgumentError, "THECORE_SESSION_MODE must be one of #{MODES.join(', ')} (got #{mode.inspect})."
        end
        return unless cookie_mode?

        origins = ModelDrivenApi.cors_origins
        return if origins.any? && origins.none? { |origin| origin.include?('*') }

        raise ArgumentError, 'THECORE_SESSION_MODE=cookie needs CORS_ORIGINS with the exact origins of the ' \
                             "frontends, without * (got #{ENV.fetch('CORS_ORIGINS', nil).inspect})."
      end

      def cookie_mode?
        mode == 'cookie'
      end

      # Whether the answer goes to a browser that must not see the token.
      def browser?(request)
        cookie_mode? && request.headers['Origin'].present?
      end

      # Unlike ModelDrivenApi.cors_origin_allowed?, no list means no origin.
      def listed_origin?(request)
        ModelDrivenApi.cors_origins.include?(request.headers['Origin'])
      end

      # Why a request authenticated by the cookie, which the browser sends by itself, is refused as forged;
      # nil when it is not. A Custom Action may write with a GET too, which carries no Origin when it is
      # same-origin: the header is what it always needs.
      def forgery(request, custom_action:)
        write = !(request.get? || request.head?)
        return 'Origin not allowed' if write && !listed_origin?(request)

        "The #{CSRF_HEADER} header is required" if (write || custom_action) && request.headers[CSRF_HEADER] != '1'
      end

      # The JWT in the session cookie; nil in legacy mode, where the cookie means nothing.
      def token(request)
        request.cookies[COOKIE_NAME].presence if cookie_mode?
      end

      # No expiry: the cookie ends with the browser, the JWT in it after SESSION_TIMEOUT_IN_MINUTES.
      def store(response, token)
        response.set_cookie(COOKIE_NAME, value: token, path: '/', secure: true, httponly: true, same_site: :strict)
      end

      private

      # Unset and blank (a compose file's empty default) are legacy.
      def mode
        ENV['THECORE_SESSION_MODE'].presence || 'legacy'
      end
    end
  end
end
