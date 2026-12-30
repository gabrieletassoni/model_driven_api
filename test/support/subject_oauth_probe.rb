# frozen_string_literal: true

# The OAuth sign-in of non-User subjects as on an installation that has it on: the return URL and the
# providers in the environment, the routes redrawn, and the subjects' OmniAuth stack in front of the
# Dummy app with a session of its own (the Dummy app is API only, and at its boot no provider is
# configured). OmniAuth runs in test mode: return_from says what the provider answers. @started_with is
# the challenge the browser started the sign-in with, if any.
module SubjectOauthProbe
  extend ActiveSupport::Concern

  RETURN_URL = 'https://app.example.com/#/'
  GOOGLE = { 'GOOGLE_CLIENT_ID' => 'gid', 'GOOGLE_CLIENT_SECRET' => 'gsecret' }.freeze
  ENTRA = { 'ENTRA_CLIENT_ID' => 'eid', 'ENTRA_CLIENT_SECRET' => 'esecret', 'ENTRA_TENANT_ID' => 'tenant-1' }.freeze
  NOTHING = { 'SUBJECT_OAUTH_RETURN_URL' => nil }.merge((GOOGLE.keys + ENTRA.keys).index_with { nil }).freeze

  included do
    setup { @failure_handler = OmniAuth.config.on_failure }
    teardown do
      OmniAuth.config.on_failure = @failure_handler
      Api::SubjectSession.oauth_resolver = nil
      OmniAuth.config.test_mode = false
      OmniAuth.config.mock_auth.clear
      Rails.application.reload_routes!
    end
  end

  def with_subject_oauth(env = GOOGLE, return_url: RETURN_URL)
    with_env(NOTHING.merge(env).merge('SUBJECT_OAUTH_RETURN_URL' => return_url)) do
      Rails.application.reload_routes!
      @session_app = subject_oauth_stack
      reset!
      yield
    end
  end

  # What config/initializers/subject_oauth.rb does at boot, on top of the Dummy app.
  def subject_oauth_stack
    return Rails.application unless Api::SubjectOauth.enabled?

    Api::SubjectOauth.handle_failures!
    stack = started_sign_in(OmniAuth::Builder.new(Rails.application) { Api::SubjectOauth.register_providers(self) })
    cache = ActiveSupport::Cache::MemoryStore.new
    ActionDispatch::Cookies.new(ActionDispatch::Session::CacheStore.new(stack, cache: cache, key: '_probe'))
  end

  # Leaves in the session what the start of the sign-in does.
  def started_sign_in(stack)
    lambda do |env|
      env['rack.session'][Api::SubjectOauth::CHALLENGE_KEY] = @started_with if @started_with
      stack.call(env)
    end
  end

  def app = @session_app || super

  # The provider sends the browser back after its sign-in: an account with +email+, or an error.
  def return_from(provider, email: nil, error: nil, params: {})
    OmniAuth.config.test_mode = true
    account = OmniAuth::AuthHash.new(provider: provider, uid: "uid-#{email}", info: { email: email })
    OmniAuth.config.mock_auth[provider.to_sym] = error || account
    get "/auth/subject/#{provider}/callback", params: params
  end

  def assert_returned_to_app(error)
    assert_response :redirect
    assert_equal "https://app.example.com/#/?error=#{error}", response.location
  end

  # On in every environment but test, where Rails turns it off: OmniAuth's check of the start reads
  # ActionController::Base's, the controller its own.
  def with_forgery_protection
    controllers = [ActionController::Base, Api::V2::Auth::SubjectOauthController]
    before = controllers.map(&:allow_forgery_protection)
    controllers.each { |controller| controller.allow_forgery_protection = true }
    yield
  ensure
    controllers.zip(before) { |controller, value| controller.allow_forgery_protection = value }
  end

  # What the block logs as an error.
  def capture_errors(&)
    errors = []
    Rails.logger.stub(:error, ->(message = nil, &_blk) { errors << message.to_s }, &)
    errors
  end
end
