require "test_helper"

class JsonWebTokenTest < ActiveSupport::TestCase
  PREVIOUS_KEY = "p" * 64

  def run(...)
    with_env("SECRET_KEY_BASE_PREVIOUS" => PREVIOUS_KEY, "SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT" => 1.hour.from_now.utc.iso8601) { super }
  end

  def token(key, exp: 30.minutes.from_now)
    JWT.encode({user_id: 7, exp: exp.to_i}, key)
  end

  test "decodes a token it encoded" do
    assert_equal 7, JsonWebToken.decode(JsonWebToken.encode(user_id: 7))[:user_id]
  end

  test "signs new tokens with the current key, never the previous one" do
    assert_raises(JWT::VerificationError) { JWT.decode(JsonWebToken.encode(user_id: 7), PREVIOUS_KEY) }
  end

  test "rejects a token signed with neither key" do
    assert_raises(JWT::VerificationError) { JsonWebToken.decode(token("x" * 64)) }
  end

  test "does not let the previous key revive an expired token" do
    assert_raises(JWT::ExpiredSignature) { JsonWebToken.decode(token(PREVIOUS_KEY, exp: 1.minute.ago)) }
  end

  test "rejects a previous-key token when the window end is not a time" do
    ENV["SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT"] = "tomorrow"
    assert_raises(JWT::VerificationError) { JsonWebToken.decode(token(PREVIOUS_KEY)) }
  end

  test "MDA-014 signs with Rails' own secret_key_base when neither the credentials nor the environment have one" do
    with_env("SECRET_KEY_BASE" => nil) do
      token = JsonWebToken.encode(user_id: 7)
      assert_equal 7, JWT.decode(token, Rails.application.secret_key_base, true, algorithm: "HS256").first["user_id"]
      assert_equal 7, JsonWebToken.decode(token)[:user_id]
    end
  end
end
