# frozen_string_literal: true

require 'test_helper'

# Cookie mode next to the other ways to authenticate, legacy mode, and what the OpenAPI documents say
# (docs/BEHAVIOUR_INVENTORY.md, MDA-158, MDA-163, MDA-164; ADR 0009, #57).
class CookieSessionTokenTest < ActionDispatch::IntegrationTest
  include CookieSessionProbe

  test 'MDA-158 Authorization wins over the cookie, also when it is refused' do
    other = create_user
    heartbeat(with_cookie(token_for(other), { 'Authorization' => "Bearer #{token_for}" }))
    assert_response :ok
    assert_equal @user.email, response.parsed_body['email']
    assert_equal @user.id, JsonWebToken.decode(response.headers['Token'])[:user_id]
    assert_nil set_cookie

    heartbeat(with_cookie(token_for, { 'Authorization' => 'Bearer garbage' }))
    assert_response :unauthorized
    assert_no_session_in_answer
  end

  test 'MDA-158 a browser sending a Bearer token is served, with no Token header and no cookie' do
    heartbeat('Origin' => FRONTEND, 'Authorization' => "Bearer #{token_for}")

    assert_response :ok
    assert_no_session_in_answer
  end

  test 'MDA-158 single session: the Bearer token of a browser, which gets no new one, stays valid' do
    single_session do
      headers = { 'Origin' => FRONTEND, 'Authorization' => "Bearer #{token_for}" }
      2.times do
        travel 1.second
        heartbeat(headers)
        assert_response :ok
      end
    end
  end

  test 'MDA-158 a machine token gets a Token header only without an Origin, and never a cookie' do
    previous = Settings.ns(:security).allowed_authorization_headers
    Settings.ns(:security).allowed_authorization_headers = 'DummyMachine'
    machine = { 'X-Dummy-Machine' => @user.id.to_s }

    heartbeat(machine.merge('Origin' => FRONTEND))
    assert_response :ok
    assert_no_session_in_answer

    heartbeat(machine)
    assert_response :ok
    assert response.headers['Token'].present?
    assert_nil set_cookie
  ensure
    Settings.ns(:security).allowed_authorization_headers = previous.to_s
  end

  test 'MDA-163 legacy mode, unset, blank or named: the cookie means nothing and a browser gets the Token header' do
    [nil, '', 'legacy'].each do |mode|
      with_env('THECORE_SESSION_MODE' => mode) do
        heartbeat(with_cookie(token_for))
        assert_response :unauthorized
        assert_equal({ 'error' => 'Token Missing token, Token Invalid or Expired token' }, response.parsed_body)

        login({ 'Origin' => SIBLING })
        assert_response :ok
        assert response.headers['Token'].present?
        assert_nil set_cookie
      end
    end
  end

  test 'MDA-164 the OpenAPI documents of v2 and v3 describe the session mode, the header and the variables' do
    { 'cookie' => 'cookie', nil => 'legacy' }.each do |mode, name|
      with_env('THECORE_SESSION_MODE' => mode) do
        %w[v2 v3].each do |version|
          get "/api/#{version}/info/openapi", headers: { 'Authorization' => "Bearer #{token_for}" }
          description = response.parsed_body.dig('info', 'description')

          assert_includes description, "\n### Browsers: session mode `#{name}`"
          ['THECORE_SESSION_MODE', 'X-Thecore-CSRF: 1', 'CORS_ORIGINS'].each do |term|
            assert_includes description, term
          end
        end
      end
    end
  end
end
