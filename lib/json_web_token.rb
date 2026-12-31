class JsonWebToken
  # Minutes a token lives when SESSION_TIMEOUT_IN_MINUTES is unset or not a positive integer (MDA-013).
  DEFAULT_SESSION_MINUTES = 31

  class << self
    def encode(payload, expiry = session_minutes.minutes.from_now.to_i)
      result = ::JWT.encode(payload.merge(exp: expiry), signing_key)
      # Single session (ALLOW_MULTISESSIONS=false) stores every token, to check it is still valid.
      # Two tokens of the same user in the same second are identical: the row is valid again. A new row
      # is saved once (a second, no-op save would run the save callbacks again, MDA-016).
      store_used_token(result, payload[:user_id]) if single_session?
      result
    end

    def store_used_token(token, user_id)
      row = UsedToken.create_with(is_valid: true).find_or_create_by!(token: token, user_id: user_id)
      row.update!(is_valid: true) unless row.is_valid
    end

    def decode(token)
      # Check if the passed token is present and valid into the UsedToken
      raise "Token is invalidated by new login" if single_session? && !UsedToken.exists?(token: token, is_valid: true)

      ::HashWithIndifferentAccess.new verified_payload(token)
    end

    # A new session for +user_id+ (login, OAuth callback): in single session every earlier token of
    # the user is retired first, so the token returned works (MDA-016, #10).
    def start_session(user_id)
      retire_tokens(user_id) if single_session?
      encode(user_id: user_id)
    end

    # The renewed token of an authenticated request: in single session the token just used is
    # retired, so one session holds one live token (MDA-017, #10).
    def renew(user_id, used_token = nil)
      fresh = encode(user_id: user_id)
      retire_tokens(user_id, except: fresh, only: used_token) if single_session?
      fresh
    end

    # Only the exact string "false" turns single session on (MDA-018).
    def single_session?
      ENV["ALLOW_MULTISESSIONS"] == "false"
    end

    # SESSION_TIMEOUT_IN_MINUTES when a positive integer, else 31 with a warning (MDA-013).
    def session_minutes
      raw = ENV["SESSION_TIMEOUT_IN_MINUTES"]
      return DEFAULT_SESSION_MINUTES if raw.nil?

      minutes = Integer(raw.strip, exception: false)
      return minutes if minutes&.positive?

      Rails.logger.warn("[model_driven_api] SESSION_TIMEOUT_IN_MINUTES=#{raw.inspect} is not a positive integer: " \
                        "tokens last #{DEFAULT_SESSION_MINUTES} minutes")
      DEFAULT_SESSION_MINUTES
    end

    private

    # Invalidates the user's tokens (all, or only +only+) but +except+, and deletes the rows no longer
    # useful: invalid ones and those older than a session.
    def retire_tokens(user_id, except: nil, only: nil)
      scope = UsedToken.where(user_id: user_id)
      scope = scope.where(token: only) if only
      scope = scope.where.not(token: except) if except
      scope.update_all(is_valid: false) # rubocop:disable Rails/SkipsModelValidations -- a flag, no validation applies
      UsedToken.where(user_id: user_id).where.not(token: except)
               .where("is_valid = FALSE OR created_at < ?", session_minutes.minutes.ago).delete_all
    end

    # Rails' own key last: in development and test it is the local one Rails generates, so a host with
    # no key set still logs in (MDA-014).
    def signing_key
      ::Rails.application.credentials.dig(:secret_key_base).presence || ENV["SECRET_KEY_BASE"].presence ||
        ::Rails.application.secret_key_base
    end

    # HS256 only, exp required (MDA-010, MDA-014). After a SECRET_KEY_BASE rotation, a token signed
    # with the previous key is still accepted until SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT (ISO 8601), so
    # app users never log in again: every authenticated response renews the token with the current
    # key. The previous key may be public, so it is never trusted without an expiry, and only a bad
    # signature falls back to it (an expired token stays expired).
    def verified_payload(token)
      ::JWT.decode(token, signing_key, true, algorithm: "HS256", required_claims: ["exp"])[0]
    rescue ::JWT::VerificationError
      previous = previous_signing_key or raise
      ::JWT.decode(token, previous, true, algorithm: "HS256", required_claims: ["exp"])[0]
    end

    def previous_signing_key
      key = ENV["SECRET_KEY_BASE_PREVIOUS"].presence or return
      expires_at = Time.iso8601(ENV["SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT"].to_s) rescue nil
      key if expires_at && Time.current < expires_at
    end
  end
end
