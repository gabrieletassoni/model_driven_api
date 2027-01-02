# frozen_string_literal: true

require 'test_helper'

# What names a Custom Action, and so which checks a request skips: the route, or `?do=`, never another
# parameter (docs/BEHAVIOUR_INVENTORY.md, MDA-165..MDA-167).
class CustomActionNameTest < ActionDispatch::IntegrationTest
  include SubjectSessionProbe

  # On the query of any path, the names of an action open to everyone.
  PUBLIC = 'ctrl=push_subscribers&action_name=vapid_public_key'
  REFUSED = { 'error' => 'Token Missing token, Token Invalid or Expired token' }.freeze

  setup do
    Endpoints::Role.public_action :open_to_all
    Endpoints::Role.define_method(:open_to_all) { |_params| [{ ran: 'open_to_all' }, 200] }
  end
  teardown { Endpoints::Role.forget_subject_action :open_to_all }

  def without_permissions(&)
    Ability.stub(:new, ->(*) { Class.new { include CanCan::Ability }.new }, &)
  end

  test 'MDA-165 a public action stays public, and only it runs, whatever do= asks' do
    ['', '?do=user_only', '?do=user_only-token', '?action_name=user_only'].each do |query|
      get "/api/v2/roles/custom_action/open_to_all#{query}"

      assert_response :ok, query
      assert_equal({ 'ran' => 'open_to_all' }, response.parsed_body)
    end
    get '/api/v2/roles?do=user_only'
    assert_response :unauthorized
  end

  test 'MDA-166 a public action named in the query opens no other path: 401 without credentials' do
    subscriber = create_push_subscriber
    %w[v2 v3].each do |version|
      ["push_subscribers/#{subscriber.id}", 'push_subscribers', "users/#{subscriber.user_id}", 'info/settings',
       'info/roles', 'raw/sql', 'users/custom_action/x'].each do |path|
        get "/api/#{version}/#{path}?#{PUBLIC}&query=select+1+as+result"

        assert_response :unauthorized, "#{version} #{path}"
        assert_equal REFUSED, response.parsed_body unless path.include?('custom_action')
      end
      delete "/api/#{version}/push_subscribers/#{subscriber.id}?#{PUBLIC}"
      assert_response :unauthorized
    end
    assert PushSubscriber.exists?(subscriber.id)
  end

  test "MDA-166 an action named in the query or the body skips none of the User's permissions" do
    role = create_role
    headers = auth_headers_for(create_user)
    without_permissions do
      %w[v2 v3].each do |version|
        ['action_name=x', 'action_name=user_only&x=/custom_action/'].each do |query|
          get "/api/#{version}/roles/#{role.id}?#{query}", headers: headers
          assert_response :forbidden, "#{version} #{query}"
          delete "/api/#{version}/roles/#{role.id}?#{query}", headers: headers
          assert_response :forbidden, "#{version} #{query}"
        end
        delete "/api/#{version}/roles/#{role.id}", params: { action_name: 'x' }.to_json, headers: headers
        assert_response :forbidden
      end
    end
    assert Role.exists?(role.id)
  end

  test "MDA-167 a subject action asked with do= needs the subject's token too, never a client's id" do
    path = "/api/v2/roles?do=whoami&current_role_id=#{@subject_role.id}"
    get path, headers: auth_headers_for(create_user)
    assert_response :unauthorized
    get path
    assert_response :unauthorized
  end

  test 'MDA-166 the query never says which model a path is about' do
    unstub = stub_endpoint(:Modelless, Class.new(NonCrudEndpoints) { define_method(:user_only) { |_| [{}, 200] } })
    Endpoints::Modelless.public_action :user_only
    %w[v2 v3].each do |version|
      get "/api/#{version}/modelless/custom_action/user_only?path=roles"
      assert_includes [401, 404], response.status
      get "/api/#{version}/roles?do=whoami&ctrl=nope", headers: auth_headers_for(create_user)
      assert_response :unauthorized
      get "/api/#{version}/roles?ctrl=push_subscribers&path=users&always_ok=1", headers: auth_headers_for(create_user)
      assert_includes response.body, @subject_role.name
    end
  ensure
    Endpoints::Modelless.forget_subject_action :user_only
    unstub.call
  end

  test 'MDA-167 what a client sends as response_headers is dropped with do= too' do
    get '/api/v2/roles?do=user_only&response_headers[Token]=forged', headers: auth_headers_for(create_user)

    assert_response :ok
    assert_not_equal 'forged', response.headers['Token']
  end
end
