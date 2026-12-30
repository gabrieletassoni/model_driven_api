# frozen_string_literal: true

# An accepted OAuth sign-in of a non-User subject, and the action exchanging its login code (ADR 0008):
# SubjectOauthProbe's provider answers for SubjectSessionProbe's Role, and Endpoints::Role gets the
# exchange a host writes.
module LoginCodeProbe
  extend ActiveSupport::Concern

  # The pair published in RFC 7636, appendix B.
  VERIFIER = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'
  CHALLENGE = 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM'

  module Exchange
    def exchange(params)
      role = Api::SubjectLoginCode.redeem(code: params[:code], verifier: params[:verifier])
      return [{ error: 'login_code_invalid' }, 422] unless role

      params[:response_headers] = { 'Token' => Api::SubjectSession.issue(role) }
      [{ id: role.id }, 200]
    end
  end

  included do
    include SubjectOauthProbe
    include SubjectSessionProbe

    setup do
      Endpoints::Role.include Exchange
      Endpoints::Role.subject_login_action :exchange
      @started_with = CHALLENGE
      Api::SubjectSession.oauth_resolver = ->(**) { [:ok, @subject_role] }
    end
    # Before SubjectSessionProbe's own teardown, which takes the probe endpoint away.
    teardown { Endpoints::Role.forget_subject_action :exchange }
  end

  # A code as the app reads it, from the end of the URL the browser goes back to.
  def accepted_code
    return_from 'google', email: 'known@example.com'
    response.location[/\?code=([\w-]+)\z/, 1] || flunk("no code in #{response.location}")
  end

  def exchange(code, verifier)
    post '/api/v2/roles/custom_action/exchange', params: { code: code, verifier: verifier }, as: :json
  end

  def assert_refused
    assert_response :unprocessable_entity
    assert_equal({ 'error' => 'login_code_invalid' }, response.parsed_body)
    assert_nil response.headers['Token']
  end
end
