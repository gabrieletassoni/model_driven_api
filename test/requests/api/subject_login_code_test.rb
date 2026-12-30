# frozen_string_literal: true

require 'test_helper'

# The one-time login code of the OAuth sign-in of non-User subjects (ADR 0008): what an accepted
# subject's browser takes back to the app, and the session the app gets for it.
class SubjectLoginCodeTest < ActionDispatch::IntegrationTest
  include LoginCodeProbe

  test 'MDA-147 an accepted subject goes back with a code, never a token, and leaves no User' do
    with_subject_oauth do
      assert_no_difference('User.count') { return_from 'google', email: 'known@example.com' }

      assert_response :redirect
      assert_match %r{\Ahttps://app\.example\.com/#/\?code=[\w-]{43}\z}, response.location
      assert_nil response.headers['Token']
    end
  end

  test 'MDA-150 the code and its verifier open the session of the accepted subject, once' do
    with_subject_oauth do
      code = accepted_code

      exchange code, VERIFIER
      assert_response :ok
      assert_equal @subject_role.id, response.parsed_body['id']
      assert_equal @subject_role, Api::SubjectSession.subject(response.headers['Token'])

      exchange code, VERIFIER
      assert_refused
    end
  end

  test 'MDA-150 the code lasts 60 seconds' do
    with_subject_oauth do
      freeze_time
      in_time = accepted_code
      late = accepted_code

      travel 59.seconds
      exchange in_time, VERIFIER
      assert_response :ok

      travel 1.second
      exchange late, VERIFIER
      assert_refused
    end
  end

  test 'MDA-152 the database keeps no code that opens a session, and forgets the expired ones' do
    with_subject_oauth do
      code = accepted_code
      assert_not_includes stored_codes.to_json, code

      travel 61.seconds
      accepted_code
      assert_equal 1, stored_codes.size
    end
  end

  test 'MDA-152 login codes are no API resource' do
    headers = auth_headers_for(create_user(admin: true))

    %w[subject_login_codes api/subject_login_codes].each do |path|
      get "/api/v2/#{path}", headers: headers
      assert_response :not_found
    end
    get '/api/v2/info/schema', headers: headers
    assert_response :ok
    assert_no_match(/login_code/i, response.body)
  end

  private

  def stored_codes
    ActiveRecord::Base.connection.select_all('SELECT * FROM subject_login_codes').to_a
  end
end
