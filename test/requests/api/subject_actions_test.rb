# frozen_string_literal: true

require 'test_helper'

module Api
  # Custom actions for a non-User API subject (model_driven_api#11). An endpoint declares subject
  # actions (reached only with a subject session token) and subject login actions (public actions
  # that start a subject session, e.g. an OTP exchange). Probe: test/support/subject_session_probe.rb.
  class SubjectActionsTest < ActionDispatch::IntegrationTest
    include SubjectSessionProbe

    %w[v2 v3].each do |api_version|
      test "MDA-066 on #{api_version} runs a subject action with the token's subject id and renews the token" do
        token = Api::SubjectSession.issue(@subject_role)

        travel 10.minutes do
          get probe_path(api_version), headers: bearer(token)

          assert_response :ok
          assert_equal @subject_role.id, response.parsed_body['id']
          renewed = response.headers['Token']
          assert_equal @subject_role, Api::SubjectSession.subject(renewed)
          assert_operator expiry_of(renewed), :>, expiry_of(token)
        end
      end
    end

    test 'MDA-066 drops the subject id a client sends' do
      other = Role.create!(name: "other-#{SecureRandom.hex(3)}")

      get probe_path, params: { current_role_id: other.id }, headers: bearer(Api::SubjectSession.issue(@subject_role))

      assert_equal @subject_role.id, response.parsed_body['id']
    end

    test 'MDA-065 lets an endpoint set only the Token response header, never the client' do
      post login_path, params: { name: @subject_role.name, response_headers: { 'X-Forged' => '1' } }, as: :json

      assert_response :ok
      assert_equal @subject_role, Api::SubjectSession.subject(response.headers['Token'])
      assert_nil response.headers['X-Other']
      assert_nil response.headers['X-Forged']

      post login_path, params: { name: 'nobody', response_headers: { 'Token' => 'forged' } }, as: :json
      assert_response :unprocessable_entity
      assert_nil response.headers['Token']
    end

    test 'MDA-067 puts Access-Control-Allow-Headers on subject-facing answers, refusals included' do
      allow_headers = 'Authorization, Content-Type'

      get probe_path
      assert_response :unauthorized
      assert_equal allow_headers, response.headers['Access-Control-Allow-Headers']

      post login_path, params: { name: 'nobody' }, as: :json
      assert_equal allow_headers, response.headers['Access-Control-Allow-Headers']

      get '/api/v2/roles/custom_action/user_only', headers: auth_headers_for(create_user)
      assert_nil response.headers['Access-Control-Allow-Headers']
    end

    test 'MDA-068 keeps subject actions closed while subject sessions are not configured' do
      token = Api::SubjectSession.issue(@subject_role)
      Api::SubjectSession.finder = nil

      get probe_path, headers: bearer(token)
      assert_response :unauthorized
    end

    test 'MDA-072 treats a custom action of a model without an Endpoints class as neither public nor subject-facing' do
      get '/api/v2/users/custom_action/whoami', headers: bearer(Api::SubjectSession.issue(@subject_role))

      assert_response :not_found
      assert_nil response.headers['Access-Control-Allow-Headers']
    end
  end
end
