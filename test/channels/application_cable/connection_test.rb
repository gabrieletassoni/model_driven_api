require "test_helper"

# The WebSocket (thecore_backend_commons' ApplicationCable::Connection) verifies a JWT through
# ThecoreBackendCommons.jwt_decoder, which this gem registers as JsonWebToken.decode (thecore
# ADR 0014 kind B, thecore_backend_commons#12): the WebSocket refuses exactly what the REST API
# refuses (a token invalidated by a newer login) and accepts what it accepts (a token signed with
# SECRET_KEY_BASE_PREVIOUS inside its window).
class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  tests ApplicationCable::Connection

  setup { @user = create_user(email: "cable@example.com") }

  def login
    AuthenticateUser.call(email: @user.email, password: TestRecords::PASSWORD).result[:jwt]
  end

  test "MDA-024 the registered decoder is model_driven_api's JsonWebToken.decode" do
    token = JsonWebToken.encode(user_id: @user.id)
    JsonWebToken.stub(:decode, ->(t) { (t == token) ? {"user_id" => 42} : raise("refused") }) do
      assert_equal 42, ThecoreBackendCommons.decode_jwt(token)[:user_id]
    end
  end

  test "MDA-025 single session: connects with a token still valid in used_tokens" do
    with_env("ALLOW_MULTISESSIONS" => "false") do
      login
      # A token issued after the last login (every authenticated REST response renews it this way).
      connect "/cable", params: {token: JsonWebToken.encode({user_id: @user.id}, 1.hour.from_now.to_i)}
      assert_equal @user, connection.current_user
    end
  end

  test "MDA-025 single session: refuses a token invalidated by a newer login" do
    with_env("ALLOW_MULTISESSIONS" => "false") do
      old_token = login
      travel 1.second # a login in the same second would issue the same token
      login
      assert_reject_connection { connect "/cable", params: {token: old_token} }
    end
  end

  test "MDA-025 accepts a token signed with SECRET_KEY_BASE_PREVIOUS while its window is open" do
    previous_key = "p" * 64
    with_env("SECRET_KEY_BASE_PREVIOUS" => previous_key, "SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT" => 1.hour.from_now.utc.iso8601) do
      connect "/cable", params: {token: JWT.encode({user_id: @user.id, exp: 30.minutes.from_now.to_i}, previous_key)}
      assert_equal @user, connection.current_user
    end
  end
end
