# frozen_string_literal: true

module Api
  module V2
    module Auth
      # The sign-in of a non-User subject with a provider (Api::SubjectOauth, ADR 0008): its start and the
      # browser's return. Every answer but the start's page is a redirect to the app. The identity comes
      # only from request.env['omniauth.auth'], which OmniAuth sets after verifying the sign-in with the
      # provider, never from parameters.
      class SubjectOauthController < ActionController::API
        # The provider comes back with a GET, which OmniAuth's state protects; a POST needs the session's
        # token, so a forged one ends in provider_error (below) and the host is never asked.
        include ActionController::RequestForgeryProtection

        protect_from_forgery with: :exception

        START_SCRIPT = 'document.forms[0].submit()'
        # The start's page has a policy of its own: the host's may refuse the script. No form-action:
        # Chrome applies it to the redirect of the form's POST too, to the provider.
        START_POLICY = "default-src 'none'; script-src 'sha256-#{Digest::SHA256.base64digest(START_SCRIPT)}'; " \
                       "base-uri 'none'; frame-ancestors 'none'".freeze
        private_constant :START_SCRIPT, :START_POLICY

        # Last resort: the browser never stays on an error page of the backend.
        rescue_from(StandardError) { |error| provider_error("#{error.class}: #{error.message}") }

        # The app, on another origin, can only navigate here with a GET, while OmniAuth starts from a POST
        # with the session's token: this page sends it.
        def start
          @started_provider = Api::SubjectOauth.providers.keys.find { |name| name == params[:provider] }
          return provider_error('provider not configured') unless @started_provider

          challenge = params[:challenge]
          return provider_error('challenge missing or malformed') unless Api::SubjectOauth.challenge?(challenge)

          session[Api::SubjectOauth::CHALLENGE_KEY] = challenge
          render_start_page("#{Api::SubjectOauth.path_prefix}/#{@started_provider}")
        end

        def callback
          auth = request.env['omniauth.auth']
          return provider_error('no verified identity') unless auth

          outcome, subject = Api::SubjectOauth.resolve(email: auth.info.email, provider: provider)
          return return_to_app(error: outcome) unless outcome == :ok

          accept(subject)
        end

        # OmniAuth's failures (Api::SubjectOauth.failure_handler).
        def failure
          type = request.env['omniauth.error.type']
          return return_to_app(error: :cancelled) if type == :access_denied

          provider_error(type.inspect)
        end

        private

        # Rails reads the parameters before rescue_from is there: a query it cannot read ends here.
        def process_action(*)
          super
        rescue ActionController::BadRequest => e
          provider_error("#{e.class}: #{e.message}")
        end

        # It holds a token of the session: never stored.
        def render_start_page(action)
          no_store
          response.headers['Content-Security-Policy'] = START_POLICY
          render html: <<~HTML.html_safe # rubocop:disable Rails/OutputSafety
            <!DOCTYPE html>
            <form action="#{ERB::Util.h(action)}" method="post">
            <input type="hidden" name="authenticity_token" value="#{ERB::Util.h(form_authenticity_token)}">
            </form>
            <script>#{START_SCRIPT}</script>
          HTML
        end

        # The code opens a session only with the verifier of the challenge this browser started with:
        # without one, no code. The challenge serves one sign-in only.
        def accept(subject)
          challenge = session.delete(Api::SubjectOauth::CHALLENGE_KEY)
          return provider_error("subject #{subject.id} accepted, no challenge from its start") if challenge.blank?

          return_to_app(code: Api::SubjectLoginCode.issue(subject: subject, challenge: challenge))
        end

        # The app reads one code, the log the reason.
        def provider_error(reason)
          Rails.logger.error("Subject OAuth #{provider}: provider_error: #{reason}")
          return_to_app(error: :provider_error)
        end

        def return_to_app(query)
          redirect_to Api::SubjectOauth.return_url_with(query), allow_other_host: true
        end

        # The configured provider's name, never the path's: that is whatever the client wrote.
        def provider
          request.env['omniauth.strategy']&.name || @started_provider || 'unknown provider'
        end
      end
    end
  end
end
