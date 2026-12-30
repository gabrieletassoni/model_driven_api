# frozen_string_literal: true

require 'test_helper'

# What the environment decides of the subjects' OAuth sign-in (ADR 0008): the providers it takes and
# the only URL the browser goes back to.
class SubjectOauthSettingsTest < ActionDispatch::IntegrationTest
  include SubjectOauthProbe

  setup { Api::SubjectSession.oauth_resolver = ->(**) { [:account_not_enabled] } }

  test 'MDA-148 Entra ID only on a single tenant: elsewhere its email claim proves nothing' do
    ['common', 'organizations', 'consumers', ' Common ', '9188040D-6C67-4C5B-B112-36A304B66DAD'].each do |tenant|
      with_subject_oauth(SubjectOauthProbe::ENTRA.merge('ENTRA_TENANT_ID' => tenant)) do
        return_from 'microsoft', email: 'known@example.com'
        assert_returned_to_app 'provider_error'
      end
    end

    with_subject_oauth(SubjectOauthProbe::ENTRA) do
      return_from 'microsoft', email: 'known@example.com'
      assert_returned_to_app 'account_not_enabled'
    end
  end

  test 'MDA-149 the return URL is the configured one, whatever the request asks' do
    with_subject_oauth do
      return_from 'google', email: 'a@example.com',
                            params: { return_url: 'https://evil.example', origin: 'https://evil.example' }
      assert_returned_to_app 'account_not_enabled'
    end
  end

  test 'MDA-149 the parameters go at the very end of the return URL' do
    { 'https://app.example.com/login' => 'https://app.example.com/login?error=account_not_enabled',
      'https://app.example.com/?lang=it#/' => 'https://app.example.com/?lang=it#/?error=account_not_enabled',
      'https://app.example.com/#/?lang=it' => 'https://app.example.com/#/?lang=it&error=account_not_enabled' }
      .each do |return_url, location|
      with_subject_oauth(return_url: return_url) do
        return_from 'google', email: 'a@example.com'
        assert_equal location, response.location
      end
    end
  end

  test 'MDA-149 off without a return URL, or with one that is no web address' do
    [nil, '', 'app.example.com', 'javascript:alert(1)', 'https://'].each do |return_url|
      with_subject_oauth(return_url: return_url) do
        get '/auth/subject/google/callback'
        assert_response :not_found
        get '/api/v2/auth/subject/google', params: { challenge: 'x' * 43 }
        assert_response :unauthorized
      end
    end
  end
end
