require "rails_helper"

# The WebSocket (thecore_backend_commons' ApplicationCable::Connection) verifies a JWT through
# ThecoreBackendCommons.jwt_decoder, which this gem registers as JsonWebToken.decode (thecore
# ADR 0014 kind B, thecore_backend_commons#12): the WebSocket refuses exactly what the REST API
# refuses (a token invalidated by a newer login) and accepts what it accepts (a token signed with
# SECRET_KEY_BASE_PREVIOUS inside its window).
RSpec.describe ApplicationCable::Connection, type: :channel do
  let(:user) { create(:user, email: "cable@example.com") }

  around do |example|
    saved = ENV.to_h.slice("ALLOW_MULTISESSIONS", "SECRET_KEY_BASE_PREVIOUS", "SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT")
    example.run
  ensure
    %w[ALLOW_MULTISESSIONS SECRET_KEY_BASE_PREVIOUS SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT].each { |k| ENV.delete(k) }
    ENV.update(saved)
  end

  def login
    AuthenticateUser.call(email: user.email, password: "password123").result[:jwt]
  end

  context "with single session (ALLOW_MULTISESSIONS=false)" do
    before { ENV["ALLOW_MULTISESSIONS"] = "false" }

    # A token issued after the last login (every authenticated REST response renews it this way).
    it "connects with a token still valid in used_tokens" do
      login
      connect "/cable", params: {token: JsonWebToken.encode({user_id: user.id}, 1.hour.from_now.to_i)}
      expect(connection.current_user).to eq(user)
    end

    it "refuses a token invalidated by a newer login" do
      old_token = login
      login
      expect { connect "/cable", params: {token: old_token} }.to have_rejected_connection
    end
  end

  it "accepts a token signed with SECRET_KEY_BASE_PREVIOUS while its window is open" do
    previous_key = "p" * 64
    ENV["SECRET_KEY_BASE_PREVIOUS"] = previous_key
    ENV["SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT"] = 1.hour.from_now.utc.iso8601
    token = JWT.encode({user_id: user.id, exp: 30.minutes.from_now.to_i}, previous_key)
    connect "/cable", params: {token: token}
    expect(connection.current_user).to eq(user)
  end
end
