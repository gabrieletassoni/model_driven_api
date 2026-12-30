# frozen_string_literal: true

require 'test_helper'

# The callback of the OAuth sign-in of non-User subjects (ADR 0008): who came back from the provider,
# and which refusal the app reads. The app is always reached again, on the configured URL only.
class SubjectOauthTest < ActionDispatch::IntegrationTest
  include SubjectOauthProbe
  include G3Helpers

  test 'MDA-144 the host refuses the account: the app gets its reason' do
    Api::SubjectSession.oauth_resolver = ->(email:) { [email == 'known@example.com' ? :no_order : :account_not_enabled] }

    with_subject_oauth do
      return_from 'google', email: 'known@example.com'
      assert_returned_to_app 'no_order'

      return_from 'google', email: 'stranger@example.com'
      assert_returned_to_app 'account_not_enabled'
    end
  end

  test 'MDA-146 the identity never comes from parameters' do
    asked = []
    Api::SubjectSession.oauth_resolver = lambda do |email:|
      asked << email
      [:account_not_enabled]
    end

    with_subject_oauth do
      # No such provider is configured, so no OmniAuth strategy verified anything.
      claimed = { email: 'known@example.com', info: { email: 'known@example.com' } }
      get '/auth/subject/microsoft/callback', params: claimed
      assert_returned_to_app 'provider_error'

      return_from 'google', email: 'real@example.com', params: { email: 'known@example.com' }
      assert_equal ['real@example.com'], asked
    end
  end

  test "MDA-144 the Users' callback stays theirs" do
    with_subject_oauth do
      account = OmniAuth::AuthHash.new(provider: 'google_oauth2', uid: 'u1', info: { email: 'nobody@example.com' })
      get '/auth/google/callback', env: { 'omniauth.auth' => account }

      assert_response :unauthorized
      assert_equal({ 'error' => 'User not registered' }, response.parsed_body)
    end
  end

  test 'MDA-146 an empty email claim is account_not_enabled, told apart in the log' do
    Api::SubjectSession.oauth_resolver = ->(**) { flunk 'the host is not asked about an account without email' }

    with_subject_oauth do
      [nil, '', '  '].each do |email|
        warns = capture_warns { return_from 'google', email: email }

        assert_returned_to_app 'account_not_enabled'
        assert_equal ['Subject OAuth google: the provider sent no email claim'], warns
      end
    end
  end

  test 'MDA-147 an accepted subject leaves no User and no token, and the log no email' do
    subject = Role.create!(name: "subject-#{SecureRandom.hex(3)}")
    Api::SubjectSession.oauth_resolver = ->(**) { [:ok, subject] }

    with_subject_oauth do
      assert_no_difference('User.count') do
        logged = capture_errors { return_from 'google', email: 'known@example.com' }
        assert_no_match(/known@example.com/, logged.join)
      end
      # No one-time login code yet: fails closed, the app is told the sign-in did not complete.
      assert_returned_to_app 'provider_error'
      assert_nil response.headers['Token']
    end
  end

  test 'MDA-147 a host that configured no rule, or whose rule fails or answers nothing, lets nobody in' do
    failing = ->(**) { raise ActiveRecord::ConnectionNotEstablished, 'database down' }

    with_subject_oauth do
      { nil => 'provider_error', failing => 'provider_error', ->(**) {} => 'account_not_enabled' }.each do |rule, error|
        Api::SubjectSession.oauth_resolver = rule
        return_from 'google', email: 'known@example.com'
        assert_returned_to_app error
      end
    end
  end

  private

  def capture_errors(&)
    errors = []
    Rails.logger.stub(:error, ->(message = nil, &_blk) { errors << message.to_s }, &)
    errors
  end
end
