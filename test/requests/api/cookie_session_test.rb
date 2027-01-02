# frozen_string_literal: true

require 'test_helper'

# Cookie mode, a User's session in the browser (docs/BEHAVIOUR_INVENTORY.md, MDA-156, MDA-157; ADR 0009, #57).
class CookieSessionTest < ActionDispatch::IntegrationTest
  include CookieSessionProbe

  test 'MDA-156 a browser login sets the session cookie and no Token header, in v2 and v3' do
    %w[v2 v3].each do |version|
      login({ 'Origin' => FRONTEND }, version: version)

      assert_response :ok
      assert_equal @user.email, response.parsed_body['email']
      assert_nil response.headers['Token']
      assert_equal @user.id, JsonWebToken.decode(cookie_token)[:user_id]
    end
  end

  test 'MDA-156 the cookie is HttpOnly, Secure, SameSite=Strict, host-only and not persistent' do
    login({ 'Origin' => FRONTEND })

    attributes = set_cookie.split('; ').drop(1).map(&:downcase)
    assert_equal %w[httponly path=/ samesite=strict secure], attributes.sort
  end

  test 'MDA-156 a login without an Origin answers the Token header and no cookie' do
    login

    assert_response :ok
    assert_equal @user.id, JsonWebToken.decode(response.headers['Token'])[:user_id]
    assert_nil set_cookie
  end

  test 'MDA-156 a login from an origin not listed is refused before the credentials are checked' do
    [SIBLING, 'null'].each do |origin|
      AuthenticateUser.stub(:call, ->(*) { flunk 'credentials checked' }) { login({ 'Origin' => origin }) }

      assert_response :forbidden
      assert_no_session_in_answer
    end
  end

  test 'MDA-156 wrong credentials set no cookie' do
    login({ 'Origin' => FRONTEND }, password: 'wrong')

    assert_response :unauthorized
    assert_no_session_in_answer
  end

  test 'MDA-157 the cookie authenticates and every answer renews it, never with a Token header' do
    token = token_for
    [BROWSER, {}].each do |headers|
      travel 1.second
      heartbeat(with_cookie(token, headers))

      assert_response :ok
      assert_nil response.headers['Token']
      assert_not_equal token, cookie_token
      token = cookie_token
      assert_equal @user.id, JsonWebToken.decode(token)[:user_id]
    end
  end

  test 'MDA-157 an answer that is an error renews the cookie too' do
    get '/api/v3/roles/0', headers: with_cookie(token_for)

    assert_response :not_found
    assert cookie_token.present?
  end

  test 'MDA-157 an expired, forged or missing cookie answers 401 and sets nothing' do
    expired = JsonWebToken.encode({ user_id: @user.id }, 1.minute.ago.to_i)
    forged = JWT.encode({ user_id: @user.id, exp: 1.hour.from_now.to_i }, 'b' * 64, 'HS256')
    [with_cookie(expired), with_cookie(forged), with_cookie(''), BROWSER].each do |headers|
      heartbeat(headers)

      assert_response :unauthorized
      assert_no_session_in_answer
    end
  end

  test 'MDA-157 a locked or deleted user loses access at the next request' do
    token = token_for
    @user.update!(locked: true)
    heartbeat(with_cookie(token))
    assert_response :unauthorized
    assert_no_session_in_answer

    @user.update!(locked: false)
    heartbeat(with_cookie(token))
    assert_response :ok

    @user.destroy!
    heartbeat(with_cookie(token))
    assert_response :unauthorized
    assert_no_session_in_answer
  end

  test 'MDA-157 single session: each renewal retires the cookie just used, a login every earlier one' do
    single_session do
      login({ 'Origin' => FRONTEND })
      first = cookie_token
      travel 1.second
      heartbeat(with_cookie(first))
      assert_response :ok
      second = cookie_token
      heartbeat(with_cookie(first))
      assert_response :unauthorized

      travel 1.second
      login({ 'Origin' => FRONTEND })
      third = cookie_token
      heartbeat(with_cookie(second))
      assert_response :unauthorized
      heartbeat(with_cookie(third))
      assert_response :ok
    end
  end
end
