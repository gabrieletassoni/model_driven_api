# frozen_string_literal: true

module Api
  # The one-time code an accepted OAuth sign-in of a non-User subject goes back to the app with
  # (Api::SubjectOauth, ADR 0008). The app exchanges it, with the verifier of the challenge it started
  # the sign-in with (PKCE's S256, RFC 7636, between the app and this backend), for the session token:
  #
  #   employee = Api::SubjectLoginCode.redeem(code: params[:code], verifier: params[:verifier])
  #   return [{ error: 'login_code_invalid' }, 422] unless employee
  #
  # Only the code's digest is stored. Not an ApplicationRecord, and in lib/: a row opens a session, so no
  # CRUD, OpenAPI or admin page may ever list or write this table.
  class SubjectLoginCode < ActiveRecord::Base # rubocop:disable Rails/ApplicationRecord
    self.table_name = 'subject_login_codes'

    VALIDITY = 60.seconds

    scope :live, -> { where(consumed_at: nil).where('expires_at > ?', Time.current) }

    class << self
      # The code for +subject+, readable only here. Forgets the expired ones.
      def issue(subject:, challenge:)
        where(expires_at: ..Time.current).delete_all
        code = SecureRandom.urlsafe_base64(32)
        create!(subject_id: subject.id, challenge: challenge, code_digest: digest(code), expires_at: VALIDITY.from_now)
        code
      end

      # The subject the code was issued for, or nil whatever is wrong: unknown, expired or spent code,
      # another browser's verifier (which spends the code), a subject no longer there.
      def redeem(code:, verifier:)
        return nil unless code.is_a?(String)

        login = live.find_by(code_digest: digest(code))&.spend
        return nil unless login&.started_by?(verifier.to_s)

        Api::SubjectSession.finder&.call(login.subject_id)
      end

      private

      # The code is 32 random bytes: a plain digest cannot be guessed back.
      def digest(code) = Digest::SHA256.hexdigest(code)
    end

    # Itself, or nil when already spent: in one statement, so of two racing requests one gets it.
    def spend
      spent = self.class.live.where(id: id).update_all(consumed_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
      self if spent == 1
    end

    def started_by?(verifier)
      expected = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
      ActiveSupport::SecurityUtils.secure_compare(challenge, expected)
    end
  end
end
