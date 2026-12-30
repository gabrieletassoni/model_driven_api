# frozen_string_literal: true

require 'test_helper'

# A sign-in of a non-User subject that OmniAuth stopped (ADR 0008): the browser goes back to the app.
class SubjectOauthFailuresTest < ActionDispatch::IntegrationTest
  include SubjectOauthProbe

  test 'MDA-145 cancelled at the provider' do
    with_subject_oauth do
      return_from 'google', error: :access_denied
      assert_returned_to_app 'cancelled'
    end
  end

  test 'MDA-145 any other failure of the sign-in is provider_error, a lost OmniAuth state included' do
    with_subject_oauth do
      return_from 'google', error: :invalid_credentials
      assert_returned_to_app 'provider_error'

      # The real strategy, back from the provider in a browser that lost the session of the start.
      OmniAuth.config.test_mode = false
      get '/auth/subject/google/callback', params: { code: 'c', state: 's' }
      assert_returned_to_app 'provider_error'
    end
  end

  test 'MDA-145 a start the CSRF check refuses goes back to the app too' do
    with_subject_oauth do
      post '/auth/subject/google'
      assert_returned_to_app 'provider_error'
    end
  end

  test 'MDA-145 a failed sign-in of a User stays with the handler it had' do
    strategy = OmniAuth::Strategies::GoogleOauth2.new(nil, 'id', 'secret', name: 'google', path_prefix: '/users/auth')
    users_handler = ->(_env) { [418, {}, ['users']] }

    answer = Api::SubjectOauth.failure_handler(users_handler)
                              .call(Rack::MockRequest.env_for('/users/auth/google/callback')
                                                     .merge('omniauth.error.strategy' => strategy))

    assert_equal 418, answer.first
  end

  test 'MDA-145 a POST to the callback without the CSRF token never reaches the host' do
    Api::SubjectSession.oauth_resolver = ->(**) { flunk 'the host is not asked about a forged request' }

    with_forgery_protection do
      with_subject_oauth do
        OmniAuth.config.test_mode = true
        OmniAuth.config.mock_auth[:google] = OmniAuth::AuthHash.new(provider: 'google', uid: '1',
                                                                    info: { email: 'known@example.com' })
        logged = capture_errors { post '/auth/subject/google/callback' }

        assert_returned_to_app 'provider_error'
        assert_match(/InvalidAuthenticityToken/, logged.join)
      end
    end
  end

  private

  # On in every environment but test, where Rails turns it off.
  def with_forgery_protection
    controller = Api::V2::Auth::SubjectOauthController
    before = controller.allow_forgery_protection
    controller.allow_forgery_protection = true
    yield
  ensure
    controller.allow_forgery_protection = before
  end
end
