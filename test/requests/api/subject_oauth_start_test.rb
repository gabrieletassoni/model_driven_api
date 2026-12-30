# frozen_string_literal: true

require 'test_helper'

# The start of the OAuth sign-in of non-User subjects (ADR 0008): an app on another origin navigates
# to it with its challenge, and the browser ends on the provider's page, or back in the app.
class SubjectOauthStartTest < ActionDispatch::IntegrationTest
  include LoginCodeProbe

  # The start itself leaves the challenge here, not the probe.
  setup { @started_with = nil }

  test 'MDA-153 from the app to the provider, through a POST with the session token, asking which account' do
    with_forgery_protection do
      with_subject_oauth(SubjectOauthProbe::GOOGLE.merge(SubjectOauthProbe::ENTRA)) do
        { 'google' => 'accounts.google.com', 'microsoft' => 'login.microsoftonline.com' }.each do |provider, host|
          submit start(provider)

          assert_response :redirect
          sign_in = URI(response.location)
          assert_equal host, sign_in.host
          query = Rack::Utils.parse_query(sign_in.query)
          assert_equal 'select_account', query['prompt']
          assert_equal "http://www.example.com/auth/subject/#{provider}/callback", query['redirect_uri']
        end
      end
    end
  end

  test 'MDA-154 a start that cannot work goes back to the app, the reason in the log' do
    malformed = [nil, '', CHALLENGE.chop, "#{CHALLENGE}\n", "#{CHALLENGE.chop}+", [CHALLENGE]]
    refused = malformed.map { |challenge| ['google', challenge, /google: .*challenge/] }
    refused << ['microsoft', CHALLENGE, /unknown provider: .*provider not configured/]

    with_subject_oauth do
      refused.each do |provider, challenge, reason|
        logged = capture_errors do
          get "/api/v2/auth/subject/#{provider}", params: { challenge: challenge }.compact
        end

        assert_returned_to_app 'provider_error'
        assert_match reason, logged.join
      end
    end
  end

  test 'MDA-154 so does a query Rails cannot even read' do
    with_subject_oauth do
      ['challenge=%FF', 'challenge=a&challenge[x]=1'].each do |query|
        get "/api/v2/auth/subject/google?#{query}"
        assert_returned_to_app 'provider_error'
      end
    end
  end

  test 'MDA-153 from the start to the session: the code answers to the verifier of the challenge it started with' do
    with_subject_oauth do
      submit start('google')
      exchange accepted_code, VERIFIER
      assert_response :ok
      assert_equal @subject_role, Api::SubjectSession.subject(response.headers['Token'])

      # Another app's challenge, e.g. a page that sends the browser here on its own.
      submit start('google', challenge: 'x' * 43)
      exchange accepted_code, VERIFIER
      assert_refused
    end
  end

  test 'MDA-155 the page of the start is stored nowhere, framed nowhere and runs its own script only' do
    with_subject_oauth do
      behind_host_policy
      script = start('google').at_css('script').text

      assert_equal 'no-store', response.headers['Cache-Control']
      policy = response.headers['Content-Security-Policy']
      assert_includes policy, "script-src 'sha256-#{Digest::SHA256.base64digest(script)}'"
      assert_not_includes policy, 'host.example'
      assert_includes policy, "default-src 'none'"
      assert_includes policy, "frame-ancestors 'none'"
      # Chrome applies it to the redirect of the form's POST too, to the provider.
      assert_not_includes policy, 'form-action'
    end
  end

  private

  # Rails' middleware with a policy of the host's, which the API-only Dummy app does not have.
  def behind_host_policy
    policy = ActionDispatch::ContentSecurityPolicy.new { |csp| csp.script_src 'https://host.example' }
    stack = ActionDispatch::ContentSecurityPolicy::Middleware.new(@session_app)
    @session_app = lambda do |env|
      stack.call(env.merge('action_dispatch.content_security_policy' => policy))
    end
    reset!
  end

  # The app's navigation: the page it gets.
  def start(provider, challenge: CHALLENGE)
    get "/api/v2/auth/subject/#{provider}", params: { challenge: challenge }.compact
    assert_response :ok
    assert_equal 'text/html', response.media_type
    Nokogiri::HTML5(response.body)
  end

  # What the page's script does.
  def submit(page)
    form = page.at_css('form')
    assert_equal 'post', form['method']
    fields = form.css('input').to_h { |input| [input['name'], input['value']] }
    post form['action'], params: fields, headers: { 'Origin' => 'http://www.example.com' }
  end
end
