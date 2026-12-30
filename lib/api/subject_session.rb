module Api
  # Sessions for a non-User API subject (model_driven_api#11): a party that is not a User (an
  # Employee, a customer, a supplier) calling the few custom actions an endpoint declares with
  # NonCrudEndpoints.subject_action. The host, or an ATOM above this one, configures which records
  # are subjects:
  #
  #   Api::SubjectSession.finder = ->(id) { Employee.find_by(id: id) }
  #   Api::SubjectSession.id_param = :current_employee_id  # where the action reads the subject id
  #
  # The token is a JWT signed with a key derived from secret_key_base for subject sessions alone
  # (key_purpose), never with JsonWebToken's key: a subject token fails AuthorizeApiRequest's
  # signature check, so it never authenticates as a User, and a User's JWT is never a subject's.
  # It carries the subject id in `sub` and expires after SESSION_TIMEOUT_IN_MINUTES, like a User's;
  # every subject action renews it in the Token header (sliding session).
  module SubjectSession
    ALGORITHM = "HS256".freeze

    # Lambda id -> subject or nil. Subject sessions are off while it is nil.
    mattr_accessor :finder
    # Derives the signing key: changing it ends every open subject session.
    mattr_accessor :key_purpose, default: "model_driven_api subject session token"
    # The params key carrying the authenticated subject id to a subject action; a value the
    # client sends under it is always dropped.
    mattr_accessor :id_param, default: :current_subject_id
    # Info endpoints (Api::V2::InfoController actions) a subject session may call besides Users.
    mattr_accessor :info_actions, default: %w[ntp]
    # Access-Control-Allow-Headers on every answer of a subject-facing action, refusals included.
    mattr_accessor :cors_allow_headers, default: "Authorization, Content-Type"

    # Who an OAuth sign-in belongs to (Api::SubjectOauth, ADR 0008): a lambda taking `email:`, the one
    # the provider verified, and returning [:ok, subject] or [reason], the refusal the app reads
    # (e.g. [:account_not_enabled]).
    mattr_accessor :oauth_resolver

    class << self
      def enabled?
        !finder.nil?
      end

      def issue(subject)
        JWT.encode({sub: subject.id, exp: timeout.from_now.to_i}, signing_key, ALGORITHM)
      end

      # The subject of a valid, unexpired token; nil for anything else (no token, another key,
      # an expired token, a subject no longer there, subject sessions not configured).
      def subject(token)
        return nil unless enabled? && token.is_a?(String) && token.present?

        payload, = JWT.decode(token, signing_key, true, algorithm: ALGORITHM)
        finder.call(payload["sub"])
      rescue JWT::DecodeError
        nil
      end

      def timeout
        JsonWebToken.session_minutes.minutes
      end

      private

      def signing_key
        Rails.application.key_generator.generate_key(key_purpose, 32)
      end
    end
  end
end
