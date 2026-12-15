# frozen_string_literal: true

require 'test_helper'

# Authentication and JWT (docs/BEHAVIOUR_INVENTORY.md, MDA-001..MDA-023; #10, #13, #15, #16).
class AuthenticationJwtTest < ActionDispatch::IntegrationTest # rubocop:disable Metrics/ClassLength -- one test per inventory entry of the seam
  setup { @user = create_user }

  def login(body = nil, version: 'v2', **fields)
    post "/api/#{version}/authenticate", params: (body || fields).to_json,
                                         headers: { 'Content-Type' => 'application/json' }
  end

  def heartbeat(authorization)
    get '/api/v2/info/heartbeat', headers: { 'Authorization' => authorization }.compact
  end

  def sign(payload, key: ENV.fetch('SECRET_KEY_BASE', nil), alg: 'HS256') = JWT.encode(payload, key, alg)

  test 'MDA-001 login answers 200, a Token header with an HS256 JWT of the user and the json_attrs body' do
    login(auth: { email: @user.email, password: TestRecords::PASSWORD })

    assert_response :ok
    header, = JWT.decode(response.headers['Token'], ENV.fetch('SECRET_KEY_BASE', nil), true, algorithm: 'HS256').reverse
    payload = JWT.decode(response.headers['Token'], ENV.fetch('SECRET_KEY_BASE', nil), true, algorithm: 'HS256').first
    assert_equal 'HS256', header['alg']
    assert_equal @user.id, payload['user_id']
    assert_in_delta 31.minutes.from_now.to_i, payload['exp'], 5
    body = response.parsed_body
    assert_equal @user.email, body['email']
    assert_includes body.keys, 'roles'
    %w[encrypted_password lock_version updated_at].each { |key| assert_not_includes body.keys, key }
  end

  test 'MDA-002 the v3 login answers the same plain JSON body and Token header' do
    login({ auth: { email: @user.email, password: TestRecords::PASSWORD } }, version: 'v3')

    assert_response :ok
    assert response.headers['Token'].present?
    assert_equal @user.email, response.parsed_body['email']
    assert_not response.parsed_body.key?('data')
  end

  test 'MDA-003 wrong credentials answer 401 AuthenticationError with WWW-Authenticate and no token' do
    [{ email: @user.email, password: 'wrong' }, { email: 'nobody@example.com', password: 'x' },
     { email: '', password: '' }].each do |auth|
      login(auth: auth)

      assert_response :unauthorized
      assert_equal({ 'error' => 'AuthenticationError' }, response.parsed_body)
      assert_equal 'Token realm=Application', response.headers['WWW-Authenticate']
      assert_nil response.headers['Token']
    end
  end

  test 'MDA-004 a locked user cannot log in, as with a wrong password' do
    @user.update!(locked: true)
    login(auth: { email: @user.email, password: TestRecords::PASSWORD })

    assert_response :unauthorized
    assert_nil response.headers['Token']
  end

  test 'MDA-005 with no local match LDAP is asked, and its active user gets a token' do
    ldap_user = @user
    asked = nil
    authenticator = Object.new
    authenticator.define_singleton_method(:authenticate) { ldap_user }
    Ldap::Authenticator.stub(:new, lambda { |**kw|
      asked = kw
      authenticator
    }) do
      login(auth: { email: @user.email, password: 'ldap-pass' })
    end

    assert_response :ok
    assert_equal({ email: @user.email, password: 'ldap-pass' }, asked)
  end

  test 'MDA-006 a login body without auth answers 400' do
    [{ email: @user.email, password: TestRecords::PASSWORD }, { auth: 'x' }, { atoken: 'machine' }].each do |body|
      login(body)

      assert_response :bad_request
      assert_equal({ 'error' => 'auth[email] and auth[password] are required' }, response.parsed_body)
    end
  end

  test 'MDA-007 an authenticated request renews the token and sets current_user_id from it' do
    token = JsonWebToken.encode(user_id: @user.id)
    travel 1.second do
      heartbeat("Bearer #{token}")
    end

    assert_response :ok
    renewed = response.headers['Token']
    assert_not_equal token, renewed
    assert_equal @user.id, JsonWebToken.decode(renewed)[:user_id]
  end

  test "MDA-008 only Authorization: Bearer <jwt> authenticates a user's JWT" do
    token = JsonWebToken.encode(user_id: @user.id)

    heartbeat("Bearer #{token}")
    assert_response :ok

    ["Token #{token}", token, "bearer #{token}", "Bearer  #{token}", "Bearer #{token} extra"].each do |value|
      heartbeat(value)
      assert_response :unauthorized, value.sub(token, '<jwt>')
      assert_equal({ 'error' => 'Token Invalid or Expired token' }, response.parsed_body)
      assert_nil response.headers['Token']
    end

    get '/api/v2/info/heartbeat', params: { token: token }
    assert_response :unauthorized
  end

  test 'MDA-009 refused tokens answer 401 with the reasons and no Token' do
    heartbeat(nil)
    assert_response :unauthorized
    assert_equal({ 'error' => 'Token Missing token, Token Invalid or Expired token' }, response.parsed_body)
    assert_equal 'Token realm=Application', response.headers['WWW-Authenticate']

    [
      'garbage',
      sign({ user_id: @user.id, exp: 1.minute.ago.to_i }),
      sign({ user_id: @user.id, exp: 1.minute.from_now.to_i }, key: 'b' * 64),
      sign({ user_id: @user.id, exp: 1.minute.from_now.to_i }, alg: 'HS512'),
      JWT.encode({ user_id: @user.id, exp: 1.minute.from_now.to_i }, nil, 'none')
    ].each do |token|
      heartbeat("Bearer #{token}")
      assert_response :unauthorized
      assert_equal({ 'error' => 'Token Invalid or Expired token' }, response.parsed_body)
      assert_nil response.headers['Token']
    end
  end

  test 'MDA-010 a token without exp answers 401' do
    heartbeat("Bearer #{sign({ user_id: @user.id })}")

    assert_response :unauthorized
    assert_equal({ 'error' => 'Token Invalid or Expired token' }, response.parsed_body)
  end

  test 'MDA-011 the token of a deleted user answers 401' do
    token = JsonWebToken.encode(user_id: @user.id)
    @user.destroy!
    heartbeat("Bearer #{token}")

    assert_response :unauthorized
    assert_equal({ 'error' => 'Token Invalid or Expired token' }, response.parsed_body)
  end

  test 'MDA-012 a token issued before a lock answers 401 without renewal' do
    token = JsonWebToken.encode(user_id: @user.id)
    @user.update!(locked: true)
    heartbeat("Bearer #{token}")

    assert_response :unauthorized
    assert_nil response.headers['Token']
  end

  def exp_minutes(value)
    with_env('SESSION_TIMEOUT_IN_MINUTES' => value) do
      ((JWT.decode(JsonWebToken.encode(user_id: 1),
                   ENV.fetch('SECRET_KEY_BASE', nil)).first['exp'] - Time.now.to_i) / 60.0).round
    end
  end

  test 'MDA-013 session length: 31 minutes by default, the env value when a positive integer, else 31 with a warning' do
    assert_equal 31, exp_minutes(nil)
    assert_equal 120, exp_minutes('120')
    log = StringIO.new
    Rails.stub(:logger, ActiveSupport::Logger.new(log)) do
      assert_equal 31, exp_minutes('abc')
      assert_equal 31, exp_minutes('0')
      assert_equal 31, exp_minutes(' ')
    end
    assert_includes log.string, 'SESSION_TIMEOUT_IN_MINUTES'
  end

  test 'MDA-014 tokens are HS256 signed with SECRET_KEY_BASE and only HS256 verifies' do
    token = JsonWebToken.encode(user_id: @user.id)

    assert_equal 'HS256', JWT.decode(token, nil, false).last['alg']
    assert_equal @user.id,
                 JWT.decode(token, ENV.fetch('SECRET_KEY_BASE', nil), true, algorithm: 'HS256').first['user_id']
    assert_raises(JWT::DecodeError) { JsonWebToken.decode(sign({ user_id: 1, exp: 1.minute.from_now.to_i }, alg: 'HS512')) }
  end

  test 'MDA-015 a previous-key token is accepted while the window is open and renewed with the current key' do
    old = sign({ user_id: @user.id, exp: 5.minutes.from_now.to_i }, key: 'p' * 64)
    with_env('SECRET_KEY_BASE_PREVIOUS' => 'p' * 64, 'SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT' => 1.day.from_now.iso8601) do
      heartbeat("Bearer #{old}")
      assert_response :ok
      assert_equal @user.id, JWT.decode(response.headers['Token'], ENV.fetch('SECRET_KEY_BASE', nil)).first['user_id']
    end
    with_env('SECRET_KEY_BASE_PREVIOUS' => 'p' * 64, 'SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT' => 'garbage') do
      heartbeat("Bearer #{old}")
      assert_response :unauthorized
    end
  end

  def single_session(&) = with_env('ALLOW_MULTISESSIONS' => 'false', &)

  test "MDA-016 single session: the login's own token works, the earlier ones of that user do not" do
    single_session do
      earlier = JsonWebToken.encode(user_id: @user.id)
      travel 1.second
      login(auth: { email: @user.email, password: TestRecords::PASSWORD })
      fresh = response.headers['Token']

      heartbeat("Bearer #{fresh}")
      assert_response :ok
      heartbeat("Bearer #{earlier}")
      assert_response :unauthorized
      heartbeat("Bearer #{JWT.encode({ user_id: @user.id, exp: 5.minutes.from_now.to_i },
                                     ENV.fetch('SECRET_KEY_BASE', nil))}")
      assert_response :unauthorized
    end
  end

  test 'MDA-017 single session: one live token per session, renewals invalidate the token used, dead rows pruned' do
    single_session do
      login(auth: { email: @user.email, password: TestRecords::PASSWORD })
      first = response.headers['Token']
      travel 1.second
      heartbeat("Bearer #{first}")
      second = response.headers['Token']
      travel 1.second
      heartbeat("Bearer #{second}")
      third = response.headers['Token']

      assert_equal [[third, true]], UsedToken.where(user_id: @user.id).pluck(:token, :is_valid)
      heartbeat("Bearer #{first}")
      assert_response :unauthorized
      heartbeat("Bearer #{third}")
      assert_response :ok
    end
  end

  # A second (no-op) save of the new row still runs the model's save callbacks, so a host that
  # broadcasts record changes announced every issued token twice.
  test 'MDA-016 a new token is stored valid in a single save' do
    saves = 0
    counter = -> { saves += 1 }
    UsedToken.set_callback(:save, :after, counter)
    token = single_session { JsonWebToken.encode(user_id: @user.id) }

    assert UsedToken.find_by!(token: token).is_valid
    assert_equal 1, saves
  ensure
    UsedToken.skip_callback(:save, :after, counter)
  end

  test 'MDA-018 only ALLOW_MULTISESSIONS=false stores tokens' do
    [nil, 'true', 'FALSE', '0'].each do |value|
      with_env('ALLOW_MULTISESSIONS' => value) { JsonWebToken.encode(user_id: @user.id) }
    end
    assert_equal 0, UsedToken.count
    single_session { JsonWebToken.encode(user_id: @user.id) }
    assert_equal 1, UsedToken.count
  end

  def with_authorization_headers(value)
    previous = Settings.ns(:security).allowed_authorization_headers
    Settings.ns(:security).allowed_authorization_headers = value
    yield
  ensure
    Settings.ns(:security).allowed_authorization_headers = previous.to_s
  end

  test 'MDA-019 Authorize<Header> commands go first; names stripped, blanks and unknown ones skipped' do
    log = StringIO.new
    Rails.stub(:logger, ActiveSupport::Logger.new(log)) do
      with_authorization_headers(' DummyMachine , ,Bogus ') do
        get '/api/v2/info/heartbeat', headers: { 'X-Dummy-Machine' => @user.id.to_s }
        assert_response :ok
        assert_equal @user.id, JsonWebToken.decode(response.headers['Token'])[:user_id]

        heartbeat("Bearer #{JsonWebToken.encode(user_id: @user.id)}")
        assert_response :ok
      end
    end
    assert_includes log.string, 'AuthorizeBogus'
  end

  def omniauth(provider:, uid:, email:)
    OmniAuth::AuthHash.new(provider: provider, uid: uid, info: { email: email, first_name: 'Ada', last_name: 'L' })
  end

  def with_oauth_routes
    ThecoreAuthCommons.stub(:oauth_vars?, true) do
      Rails.application.reload_routes!
      yield
    end
  ensure
    Rails.application.reload_routes!
  end

  test "MDA-020 the OAuth callback matches provider and uid with the web's names and answers the login's body" do
    linked = create_user(oauth_provider: 'google', oauth_uid: 'g-123')
    with_oauth_routes do
      get '/auth/google_oauth2/callback',
          env: { 'omniauth.auth' => omniauth(provider: 'google_oauth2', uid: 'g-123', email: 'changed@example.com') }
    end

    assert_response :ok
    assert_equal linked.id, JsonWebToken.decode(response.headers['Token'])[:user_id]
    assert_equal JSON.parse(linked.reload.to_json(User.json_attrs)).keys.sort, response.parsed_body.keys.sort
  end

  test 'MDA-020 the OAuth callback refuses an unknown or locked user with 401 User not registered' do
    locked = create_user(oauth_provider: 'google', oauth_uid: 'g-9', locked: true)
    with_oauth_routes do
      get '/auth/google_oauth2/callback',
          env: { 'omniauth.auth' => omniauth(provider: 'google_oauth2', uid: 'g-9', email: locked.email) }
      assert_response :unauthorized
      assert_equal({ 'error' => 'User not registered' }, response.parsed_body)
    end
  end

  test 'MDA-021 the OAuth callback in single session issues one working token' do
    single_session do
      create_user(oauth_provider: 'google', oauth_uid: 'g-7')
      with_oauth_routes do
        get '/auth/google_oauth2/callback',
            env: { 'omniauth.auth' => omniauth(provider: 'google_oauth2', uid: 'g-7', email: 'x@example.com') }
      end

      assert_response :ok
      token = response.headers['Token']
      assert_equal 1, UsedToken.where(token: token, is_valid: true).count
      heartbeat("Bearer #{token}")
      assert_response :ok
    end
  end

  test 'MDA-022 the OAuth failure route answers 401' do
    with_oauth_routes { get '/api/v2/auth/failure' }

    assert_response :unauthorized
    assert_equal({ 'error' => 'OAuth authentication failed' }, response.parsed_body)
  end
  test 'MDA-139 the login email is stripped and downcased: capitals or spaces log in, wrong password still 401' do
    capitalized = create_user(email: 'mixed.case@example.com')
    capitalized.update_column(:email, 'Mixed.Case@Example.com') # rubocop:disable Rails/SkipsModelValidations -- a legacy row
    [@user.email.upcase, "  #{@user.email}  "].each do |email|
      login(auth: { email: email, password: TestRecords::PASSWORD })

      assert_response :ok, email
      payload = JWT.decode(response.headers['Token'], ENV.fetch('SECRET_KEY_BASE', nil), true, algorithm: 'HS256').first
      assert_equal @user.id, payload['user_id']
    end
    login(auth: { email: ' mixed.case@EXAMPLE.com', password: TestRecords::PASSWORD })

    assert_response :ok
    login(auth: { email: @user.email.upcase, password: 'wrong' })

    assert_response :unauthorized
  end
end
