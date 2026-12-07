require "test_helper"

# A locked user (users.locked, set from RailsAdmin) is refused on every API channel: login with
# a password or through LDAP, every request with a JWT still valid from before the lock (which
# must not be renewed either), and the OAuth callback (private ticket 6051). Unlocked users change nothing.
class Api::V2::LockedUserTest < ActionDispatch::IntegrationTest
  setup do
    @password = "password123"
    @user = create_user
  end

  def lock(record) = record.update_columns(locked: true)

  def authenticate(password)
    post "/api/v2/authenticate", params: {auth: {email: @user.email, password: password}}, as: :json
  end

  # The refusal must look like a wrong password: same status (401 in production, where
  # ApiExceptionManagement maps AccessDenied; the bare exception elsewhere), no token.
  def wrong_password_status
    authenticate("Wrong-Pass-123!")
    response.status
  end

  def jwt_headers
    {"Authorization" => "Bearer #{JsonWebToken.encode(user_id: @user.id)}", "Accept" => "application/json"}
  end

  # POST /api/v2/authenticate

  test "POST /api/v2/authenticate gives an unlocked user a token" do
    authenticate(@password)

    assert_response :ok
    assert response.headers["Token"].present?
  end

  test "POST /api/v2/authenticate refuses a locked user with the right password, like a wrong password" do
    expected_status = wrong_password_status
    lock(@user)

    authenticate(@password)

    assert_equal expected_status, response.status
    assert_not_equal 200, response.status
    assert_nil response.headers["Token"]
  end

  test "POST /api/v2/authenticate refuses a locked user that LDAP authenticates, like a wrong password" do
    expected_status = wrong_password_status
    lock(@user)
    ldap_user = @user.reload
    authenticator = Object.new
    authenticator.define_singleton_method(:authenticate) { |*| ldap_user }

    Ldap::Authenticator.stub(:new, authenticator) { authenticate("the-ldap-password") }

    assert_equal expected_status, response.status
    assert_nil response.headers["Token"]
  end

  # A request with a JWT issued before the lock

  test "a request with a JWT issued before the lock is served, with a renewed token, while the user is unlocked" do
    get "/api/v2/roles?always_ok=true", headers: jwt_headers

    assert_response :ok
    assert response.headers["Token"].present?
  end

  test "a request with a JWT issued before the lock answers 401 without renewing the token once the user is locked" do
    headers = jwt_headers
    lock(@user)

    get "/api/v2/roles?always_ok=true", headers: headers

    assert_response :unauthorized
    assert_nil response.headers["Token"]
  end
end

# The OAuth routes exist only when a provider is configured, so the callback is routed here by hand,
# with request.env["omniauth.auth"] set as the OmniAuth middleware would.
class Api::V2::Auth::OauthControllerTest < ActionController::TestCase
  tests Api::V2::Auth::OauthController

  setup do
    @routes = ActionDispatch::Routing::RouteSet.new.tap do |set|
      set.draw { get "auth/:provider/callback", to: "api/v2/auth/oauth#callback" }
    end
    @user = create_user
  end

  def oauth_callback_for(email)
    request.env["omniauth.auth"] = OmniAuth::AuthHash.new(
      provider: "google", uid: "123", info: {email: email, first_name: "Work", last_name: "Er"}
    )
    get :callback, params: {provider: "google"}
  end

  test "gives an unlocked user a token" do
    oauth_callback_for(@user.email)

    assert_response :ok
    assert response.headers["Token"].present?
  end

  test "refuses a locked user" do
    @user.update_columns(locked: true)

    oauth_callback_for(@user.email)

    assert_response :unauthorized
    assert_nil response.headers["Token"]
  end
end
