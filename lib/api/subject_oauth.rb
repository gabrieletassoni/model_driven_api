# frozen_string_literal: true

module Api
  # The OAuth sign-in of non-User subjects (ADR 0008), next to the Users' own: the same providers and
  # credentials, an OmniAuth stack and callback of its own under /auth/subject, no `users` row. The
  # browser always goes back to the app, on SUBJECT_OAUTH_RETURN_URL and nowhere else. Off without it.
  module SubjectOauth
    # Entra ID's endpoints open to accounts of any tenant, the last one being `consumers` by its id.
    SHARED_ENTRA_TENANTS = %w[common organizations consumers 9188040d-6c67-4c5b-b112-36a304b66dad].freeze

    # Where the start of the sign-in leaves the app's challenge in the browser's session.
    CHALLENGE_KEY = 'subject_oauth_challenge'

    class << self
      # Whether +value+ is an S256 challenge (RFC 7636): a SHA-256 in URL-safe Base64, no padding.
      def challenge?(value)
        value.is_a?(String) && value.match?(/\A[\w-]{43}\z/)
      end

      # Where the subjects' OmniAuth stack answers, under RAILS_RELATIVE_URL_ROOT as the routes.
      def path_prefix
        "#{ENV.fetch('RAILS_RELATIVE_URL_ROOT', '/').chomp('/')}/auth/subject"
      end

      # Only with a web address to go back to.
      def enabled?
        uri = URI.parse(return_url)
        uri.is_a?(URI::HTTP) && uri.host.present?
      rescue URI::InvalidURIError
        false
      end

      def return_url
        ENV['SUBJECT_OAUTH_RETURN_URL'].to_s.strip
      end

      # The return URL with +params+ at its very end: after the # of an app with hash routing, where a
      # URI library would put the query before it.
      def return_url_with(params)
        separator = return_url.split('#', 2).last.include?('?') ? '&' : '?'
        "#{return_url}#{separator}#{params.to_query}"
      end

      # [:ok, subject] or [reason], by the host's rule (Api::SubjectSession.oauth_resolver). Without
      # an email the host is not asked and no other claim is tried (Entra ID's UPN is not an email):
      # the app reads the same refusal as for an unknown account, the log tells them apart.
      def resolve(email:, provider:)
        if email.blank?
          Rails.logger.warn("Subject OAuth #{provider}: the provider sent no email claim")
          return [:account_not_enabled]
        end

        outcome, subject = Api::SubjectSession.oauth_resolver.call(email: email)
        return [:account_not_enabled] if outcome.nil? || (outcome == :ok && subject.nil?)

        [outcome, subject]
      end

      # Registers the configured providers on +builder+, an OmniAuth::Builder.
      def register_providers(builder)
        providers.each_value do |settings|
          builder.provider(settings[:strategy], settings[:options].merge(path_prefix: path_prefix))
        end
      end

      # The Users' providers, less Entra ID on a shared tenant: subjects are recognised by email alone,
      # and there anyone's tenant can put any address in the email claim.
      def providers
        ThecoreAuthCommons.oauth_providers.reject do |_name, settings|
          SHARED_ENTRA_TENANTS.include?(settings[:options][:tenant_id].to_s.strip.downcase)
        end
      end

      # OmniAuth has one failure handler for every stack, and Devise's raises on a path that is not
      # its own: the failures of the subjects' stack go to SubjectOauthController#failure, any other
      # to +others+, the handler there was.
      def failure_handler(others)
        lambda do |env|
          next others.call(env) unless env['omniauth.error.strategy']&.options&.path_prefix == path_prefix

          'Api::V2::Auth::SubjectOauthController'.constantize.action(:failure).call(env)
        end
      end

      def handle_failures!
        require 'devise/omniauth' # sets Devise's handler when loaded: never after ours
        OmniAuth.config.on_failure = failure_handler(OmniAuth.config.on_failure)
      end
    end
  end
end
