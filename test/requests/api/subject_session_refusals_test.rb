# frozen_string_literal: true

require 'test_helper'

module Api
  # How the API refuses a request carrying a subject session token (model_driven_api#11, #12): 401
  # only when the token is missing, expired or forged; a valid session gets 403 where the path serves
  # Users and 404 where it serves nothing, so its client never mistakes it for an expired session.
  # Probe: test/support/subject_session_probe.rb.
  class SubjectSessionRefusalsTest < ActionDispatch::IntegrationTest
    include SubjectSessionProbe

    test "MDA-066 answers 401 without a token, with an expired one or with a User's JWT, and renews nothing" do
      expired = Api::SubjectSession.issue(@subject_role)
      user_jwt = JsonWebToken.encode(user_id: create_user.id)

      [{}, bearer(user_jwt)].each do |headers|
        get probe_path, headers: headers
        assert_response :unauthorized
        assert_nil response.headers['Token']
      end
      travel(Api::SubjectSession.timeout + 1.minute) do
        get probe_path, headers: bearer(expired)
        assert_response :unauthorized
      end
    end

    test 'MDA-071 never authenticates a subject token as a User: 403 on what exists for Users, renewing nothing' do
      token = Api::SubjectSession.issue(@subject_role)

      ['/api/v2/roles', '/api/v2/info/heartbeat', '/api/v2/roles/custom_action/user_only',
       '/api/v3/roles', '/api/v3/roles/custom_action/user_only'].each do |path|
        get path, headers: bearer(token)
        assert_equal 403, response.status, "expected 403 on #{path}"
        assert_nil response.headers['Token']
        assert_nil response.headers['WWW-Authenticate']
      end
    end

    # A valid subject session must not look expired to its client (model_driven_api#12): a path that
    # serves nothing answers 404, so a frontend can tell it from a session to renew.
    test 'MDA-071 answers 404 to a valid subject session on a path that serves nothing' do
      token = Api::SubjectSession.issue(@subject_role)

      ['/api/v2/roles/custom_action/no_such_action', '/api/v2/no_such_models/custom_action/whoami',
       '/api/v2/no_such_models', '/api/v3/roles/custom_action/no_such_action',
       '/api/v3/no_such_models/custom_action/whoami'].each do |path|
        get path, headers: bearer(token)
        assert_equal 404, response.status, "expected 404 on #{path}"
        assert_nil response.headers['Token']
      end
    end

    test 'MDA-071 still answers 401 to an expired or forged subject token on a path that serves nothing' do
      token = Api::SubjectSession.issue(@subject_role)

      travel(Api::SubjectSession.timeout + 1.minute) do
        get '/api/v2/roles/custom_action/no_such_action', headers: bearer(token)
        assert_response :unauthorized
      end

      get '/api/v2/roles/custom_action/no_such_action', headers: bearer('forged')
      assert_response :unauthorized
    end

    test 'MDA-070 info/ntp answers a subject session and renews its token, on v2 and v3' do
      %w[v2 v3].each do |api_version|
        get "/api/#{api_version}/info/ntp", headers: bearer(Api::SubjectSession.issue(@subject_role))

        assert_response :ok
        assert response.parsed_body['server_time_utc'].present?
        assert_equal @subject_role, Api::SubjectSession.subject(response.headers['Token'])
      end
    end

    test 'MDA-070 info/ntp still answers Users, and refuses an expired subject token' do
      user = create_user
      get '/api/v2/info/ntp', headers: auth_headers_for(user)
      assert_response :ok
      assert_equal user.id, JWT.decode(response.headers['Token'], nil, false).first['user_id']

      token = Api::SubjectSession.issue(@subject_role)
      travel(Api::SubjectSession.timeout + 1.minute) do
        get '/api/v2/info/ntp', headers: bearer(token)
        assert_response :unauthorized
      end
    end

    test 'MDA-070 info/ntp does not open the other info endpoints to a subject' do
      get '/api/v2/info/heartbeat', headers: bearer(Api::SubjectSession.issue(@subject_role))
      assert_response :forbidden
    end
  end
end
