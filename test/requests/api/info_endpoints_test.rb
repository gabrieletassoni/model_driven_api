# frozen_string_literal: true

require 'test_helper'

# info endpoints after the 2026-12-13 decisions (docs/BEHAVIOUR_INVENTORY.md, MDA-097, MDA-100, MDA-101; #23).
class InfoEndpointsTest < ActionDispatch::IntegrationTest
  setup { @user = create_user }

  # Runs the block as if the browser had a signed-in Devise session of +user+ (Warden's proxy, which
  # the Warden middleware puts in request.env, answers user(:user) from the session).
  def with_signed_in_session(user)
    Warden::Proxy.alias_method :__mda_original_user, :user
    Warden::Proxy.define_method(:user) { |scope = nil, *| scope == :user ? user : nil }
    yield
  ensure
    Warden::Proxy.alias_method :user, :__mda_original_user
    Warden::Proxy.remove_method :__mda_original_user
  end

  test 'MDA-097 openapi and swagger need a token or a signed-in session; version stays public' do
    %w[v2 v3].each do |version|
      %w[openapi swagger].each do |action|
        get "/api/#{version}/info/#{action}"
        assert_response :unauthorized

        get "/api/#{version}/info/#{action}", headers: auth_headers_for(@user)
        assert_response :ok
        assert_equal '3.0.0', response.parsed_body['openapi']

        with_signed_in_session(@user) { get "/api/#{version}/info/#{action}" }
        assert_response :ok
      end
      get "/api/#{version}/info/version"
      assert_response :ok
    end
    @user.update!(locked: true)
    with_signed_in_session(@user) { get '/api/v2/info/openapi' }
    assert_response :unauthorized
  end

  test 'MDA-100 the server clock in UTC' do
    get '/api/v2/info/ntp', headers: auth_headers_for(@user)

    assert_match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z\z/, response.parsed_body['server_time_utc'])
  end

  test "MDA-101 translations: the locale's tree, an unavailable locale falls back to it" do
    get '/api/v2/info/translations', params: { locale: 'en' }, headers: auth_headers_for(@user)
    english = response.parsed_body
    get '/api/v2/info/translations', headers: auth_headers_for(@user)
    italian = response.parsed_body

    get '/api/v2/info/translations', params: { locale: 'xx' }, headers: auth_headers_for(@user)
    assert_response :ok
    assert_equal italian, response.parsed_body
    assert_not_equal english, italian
  end
end
