require "test_helper"

# Rotating SECRET_KEY_BASE (private ticket 5836): for a short window after a rotation, a JWT signed with
# the previous key is still accepted, and the response renews it with the current key, so app
# users never have to log in again.
class Api::V2::SecretKeyRotationTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @previous_key = "p" * 64
    token_from_previous_key = JWT.encode({user_id: @user.id, exp: 30.minutes.from_now.to_i}, @previous_key)
    @headers = {"Authorization" => "Bearer #{token_from_previous_key}", "Accept" => "application/json"}
  end

  def open_window(&)
    with_env("SECRET_KEY_BASE_PREVIOUS" => @previous_key, "SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT" => 1.hour.from_now.utc.iso8601, &)
  end

  test "while the previous key's window is open accepts a token signed with the previous key" do
    open_window do
      get "/api/v2/roles?always_ok=true", headers: @headers
      assert_response :ok
    end
  end

  test "while the previous key's window is open renews it with a token signed with the current key" do
    open_window do
      get "/api/v2/roles?always_ok=true", headers: @headers
      renewed = response.headers["Token"]
      assert_nothing_raised { JWT.decode(renewed, ENV["SECRET_KEY_BASE"]) }
    end
  end

  test "rejects a token signed with the previous key once its window has closed" do
    with_env("SECRET_KEY_BASE_PREVIOUS" => @previous_key, "SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT" => 1.minute.ago.utc.iso8601) do
      get "/api/v2/roles?always_ok=true", headers: @headers
      assert_response :unauthorized
    end
  end

  test "rejects a token signed with the previous key when no window end is set" do
    with_env("SECRET_KEY_BASE_PREVIOUS" => @previous_key, "SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT" => nil) do
      get "/api/v2/roles?always_ok=true", headers: @headers
      assert_response :unauthorized
    end
  end
end
