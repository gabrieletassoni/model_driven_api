require "test_helper"

class ApiV3AuthenticationTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @payload = {auth: {email: @user.email, password: TestRecords::PASSWORD}}
  end

  # POST /api/v3/authenticate

  test "POST /api/v3/authenticate returns HTTP 200 with valid credentials" do
    post "/api/v3/authenticate", params: @payload.to_json,
      headers: {"Content-Type" => "application/json"}
    assert_response :ok
  end

  test "POST /api/v3/authenticate returns a Token header" do
    post "/api/v3/authenticate", params: @payload.to_json,
      headers: {"Content-Type" => "application/json"}
    assert_predicate response.headers["Token"], :present?
  end

  test "POST /api/v3/authenticate returns user JSON in the body" do
    post "/api/v3/authenticate", params: @payload.to_json,
      headers: {"Content-Type" => "application/json"}
    json = JSON.parse(response.body)
    assert_equal @user.email, json["email"]
  end

  test "POST /api/v3/authenticate does not return a Token header with wrong password" do
    # ApiExceptionManagement rescue_from is production-only; in test the
    # AccessDenied exception propagates as 500. We only verify no token is issued.
    post "/api/v3/authenticate",
      params: {auth: {email: @user.email, password: "wrong"}}.to_json,
      headers: {"Content-Type" => "application/json"}
    assert_nil response.headers["Token"]
  end
end
