# frozen_string_literal: true

require 'test_helper'

# Cookie mode, requests another site could make the browser send (docs/BEHAVIOUR_INVENTORY.md, MDA-159,
# MDA-160; ADR 0009, #57).
class CookieSessionCsrfTest < ActionDispatch::IntegrationTest
  include CookieSessionProbe
  include G3Helpers

  CSRF = { 'X-Thecore-CSRF' => '1' }.freeze
  # What a page that is not a listed frontend's can send: each lacks the Origin or the header.
  FORGED = {
    'no Origin nor header' => {},
    'no Origin' => CSRF,
    'no header' => { 'Origin' => FRONTEND },
    'another value' => { 'Origin' => FRONTEND, 'X-Thecore-CSRF' => 'true' },
    'a sibling subdomain' => CSRF.merge('Origin' => SIBLING),
    'an opaque origin' => CSRF.merge('Origin' => 'null')
  }.freeze

  setup do
    @role = create_role(name: 'before')
    runs = @runs = []
    @unstub = stub_endpoint(:Role, Class.new(NonCrudEndpoints) do
      define_method(:probe) do |params|
        runs << params[:request_verb]
        params[:response_headers] = { 'Token' => 'from the endpoint' }
        [{ user: params[:current_user_id] }, 200]
      end
    end)
  end
  teardown { @unstub.call }

  def assert_refused(label)
    assert_response :forbidden, label
    assert_no_session_in_answer
  end

  test 'MDA-159 a write with the cookie needs a listed Origin and the CSRF header: 403, nothing runs' do
    FORGED.each do |label, headers|
      sent = with_cookie(token_for, headers)
      %w[v2 v3].each do |version|
        post "/api/#{version}/roles", params: write_body(version, 'forged'), as: :json, headers: sent
        assert_refused(label)
        %i[put patch].each do |verb|
          public_send(verb, "/api/#{version}/roles/#{@role.id}", params: write_body(version, 'forged'), as: :json,
                                                                 headers: sent)
          assert_refused(label)
        end
        delete "/api/#{version}/roles/#{@role.id}", headers: sent
        assert_refused(label)
      end
    end
    assert_equal ['before'], Role.pluck(:name)
  end

  test 'MDA-159 a write from a listed frontend with the header runs and renews the cookie' do
    %w[v2 v3].each do |version|
      patch "/api/#{version}/roles/#{@role.id}", params: write_body(version, "by #{version}"), as: :json,
                                                 headers: with_cookie(token_for)

      assert_response :ok
      assert cookie_token.present?
      assert_equal "by #{version}", @role.reload.name
    end
  end

  test 'MDA-159 single session: a refused write leaves the session as it was' do
    single_session do
      token = token_for
      travel 1.second
      delete "/api/v2/roles/#{@role.id}", headers: with_cookie(token, {})
      assert_response :forbidden
      heartbeat(with_cookie(token))
      assert_response :ok
    end
  end

  test 'MDA-159 reads need neither, and a write without the cookie neither' do
    get "/api/v2/roles/#{@role.id}", headers: with_cookie(token_for, {})
    assert_response :ok

    bearer = { 'Authorization' => "Bearer #{token_for}" }
    delete "/api/v2/roles/#{@role.id}", headers: with_cookie(token_for, bearer)
    assert_response :ok
  end

  test 'MDA-160 a Custom Action needs the header with any method, however it is named' do
    paths = ['/api/v2/roles/custom_action/probe', '/api/v3/roles/custom_action/probe', '/api/v2/roles?do=probe',
             "/api/v2/roles/#{@role.id}?do=probe-token"]
    paths.each do |path|
      [{}, { 'Origin' => FRONTEND }].each do |headers|
        get path, headers: with_cookie(token_for, headers)
        assert_refused(path)
      end
      post path.sub("/#{@role.id}", ''), headers: with_cookie(token_for, CSRF)
      assert_refused(path)
    end
    assert_empty @runs

    paths.each do |path|
      get path, headers: with_cookie(token_for, CSRF)
      assert_response :ok, path
      assert_equal({ 'user' => @user.id }, response.parsed_body)
    end
    assert_equal ['GET'] * paths.size, @runs
  end

  test "MDA-160 the Token header an endpoint sets does not reach a browser's User session" do
    get '/api/v2/roles/custom_action/probe', headers: with_cookie(token_for, CSRF)
    assert_response :ok
    assert_nil response.headers['Token']

    get '/api/v2/roles/custom_action/probe', headers: BROWSER.merge('Authorization' => "Bearer #{token_for}")
    assert_response :ok
    assert_nil response.headers['Token']

    get '/api/v2/roles/custom_action/probe', headers: { 'Authorization' => "Bearer #{token_for}" }
    assert_equal 'from the endpoint', response.headers['Token']
  end
end
