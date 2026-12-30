# frozen_string_literal: true

module Api
  module V2
    module Auth
      # The browser back from the provider's sign-in of a non-User subject (Api::SubjectOauth, ADR 0008).
      # Every answer is a redirect to the app. The identity comes only from request.env['omniauth.auth'],
      # which OmniAuth sets after verifying the sign-in with the provider, never from parameters.
      class SubjectOauthController < ActionController::API
        # The provider comes back with a GET, which OmniAuth's state protects; a POST needs the session's
        # token, so a forged one ends in provider_error (below) and the host is never asked.
        include ActionController::RequestForgeryProtection

        protect_from_forgery with: :exception

        # Last resort: the browser never stays on an error page of the backend.
        rescue_from(StandardError) { |error| provider_error("#{error.class}: #{error.message}") }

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

        # The strategy's name, never the path's: that is whatever the client wrote.
        def provider
          request.env['omniauth.strategy']&.name || 'unknown provider'
        end
      end
    end
  end
end
