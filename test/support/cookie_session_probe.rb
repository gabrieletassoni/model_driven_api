# frozen_string_literal: true

# A browser against an installation in cookie mode (ADR 0009): the environment for each test, requests
# with the Origin and the CSRF header a frontend sends, and the session cookie as the answer sets it.
# Cookies go as a Cookie header: the test session's own jar never sends a Secure one over http.
module CookieSessionProbe
  extend ActiveSupport::Concern

  FRONTEND = 'https://app.example.com'
  # Same site as the backend, so SameSite lets its requests through, but not in CORS_ORIGINS.
  SIBLING = 'https://other.example.com'
  COOKIE = '__Host-thecore_session'
  BROWSER = { 'Origin' => FRONTEND, 'X-Thecore-CSRF' => '1' }.freeze

  included do
    include ActiveSupport::Testing::TimeHelpers

    setup { @user = create_user }
  end

  def run(...)
    with_env('THECORE_SESSION_MODE' => 'cookie', 'CORS_ORIGINS' => "https://else.example.com, #{FRONTEND}") { super }
  end

  def login(headers = {}, version: 'v2', password: TestRecords::PASSWORD)
    post "/api/#{version}/authenticate", params: { auth: { email: @user.email, password: password } }, as: :json,
                                         headers: headers
  end

  # The Set-Cookie line of the session, nil when the answer sets none.
  def set_cookie
    Array(response.headers['Set-Cookie']).flat_map { |value| value.split("\n") }
                                         .find { |line| line.start_with?("#{COOKIE}=") }
  end

  # The JWT the answer leaves in the browser.
  def cookie_token = set_cookie && set_cookie[/\A#{COOKIE}=([^;]*)/o, 1]

  def token_for(user = @user) = JsonWebToken.encode(user_id: user.id)

  def with_cookie(token, headers = BROWSER) = { 'Cookie' => "#{COOKIE}=#{token}" }.merge(headers)

  def heartbeat(headers) = get('/api/v2/info/heartbeat', headers: headers)

  # The body that names a Role, as each version reads it.
  def write_body(version, name)
    version == 'v3' ? { data: { type: 'role', attributes: { name: name } } } : { role: { name: name } }
  end

  def single_session(&) = with_env('ALLOW_MULTISESSIONS' => 'false', &)

  def assert_refused(label)
    assert_response :forbidden, label
    assert_no_session_in_answer
  end

  def assert_no_session_in_answer
    assert_nil response.headers['Token']
    assert_nil set_cookie
  end
end
