# frozen_string_literal: true

require 'test_helper'

# Custom actions (docs/BEHAVIOUR_INVENTORY.md, MDA-058..MDA-064, MDA-073, MDA-074; #20).
class CustomActionsTest < ActionDispatch::IntegrationTest # rubocop:disable Metrics/ClassLength -- one test per inventory entry of the seam
  include G3Helpers

  module Printing
    def print_label(params) = [{ printed: params[:barcode] }, 200]
  end

  def probe_endpoint # rubocop:disable Metrics/MethodLength -- the probe endpoint's actions
    Class.new(NonCrudEndpoints) do
      include Printing

      def echo(params)
        [
          { current_user_id: params[:current_user_id], token: params[:token], verb: params[:request_verb],
            id: params[:id], seen: params[:x] }, 201
        ]
      end

      def bare(_params) = { ok: true }

      def open_door(params) = [{ current_user_id: params[:current_user_id] }, 200]
    end
  end

  setup do
    @user = create_user
    @headers = auth_headers_for(@user).merge('Content-Type' => 'application/json', 'Accept' => 'application/json')
    @unstub = stub_endpoint(:Role, probe_endpoint)
    Endpoints::Role.public_action :open_door
    @role = create_role
  end

  teardown do
    Endpoints::Role.forget_subject_action :open_door
    @unstub.call
  end

  def with_authorization_switch(value)
    previous = Settings.ns(:security).authorize_custom_actions
    Settings.ns(:security).authorize_custom_actions = value
    yield
  ensure
    Settings.ns(:security).authorize_custom_actions = previous.to_s
  end

  def with_ability(rules, &)
    ability = Object.new.extend(CanCan::Ability)
    ability.instance_exec(@user, &rules)
    Ability.stub(:new, ->(*) { ability }, &)
  end

  test 'MDA-058 an action is reached through /custom_action/ (v2, v3, any verb, with an id) or ?do=' do
    get '/api/v2/roles/custom_action/echo?x=1', headers: @headers
    assert_response :created
    assert_equal '1', response.parsed_body['seen']

    get '/api/v3/roles/custom_action/echo', headers: @headers
    assert_response :created
    assert_not response.parsed_body.key?('data')

    patch "/api/v2/roles/custom_action/echo/#{@role.id}", headers: @headers
    assert_equal ['PATCH', @role.id.to_s], response.parsed_body.values_at('verb', 'id')

    get '/api/v2/roles?do=echo', headers: @headers
    assert_response :created
    get '/api/v2/roles/custom_action/bare', headers: @headers
    assert_response :ok
    assert_equal({ 'ok' => true }, response.parsed_body)
  end

  test 'MDA-058 ?do=<action>-<token> dispatches <action> (the token is for the machine-token command)' do
    get '/api/v2/roles?do=echo-sometoken', headers: @headers

    assert_response :created
  end

  test 'MDA-059 the authorization switch is off by default: any authenticated user runs a /custom_action/' do
    with_ability(proc { can :read, User }) do
      get '/api/v2/roles/custom_action/echo', headers: @headers
    end
    assert_response :created
  end

  test 'MDA-059 switch on: an action needs can :<action> on the model or record, public ones excepted' do
    with_authorization_switch('true') do
      with_ability(proc { can :read, Role }) do
        get '/api/v2/roles/custom_action/echo', headers: @headers
        assert_response :forbidden
        get '/api/v2/roles?do=echo', headers: @headers
        assert_response :forbidden
        get '/api/v2/roles/custom_action/open_door'
        assert_response :ok
      end
      with_ability(proc { can :echo, Role }) do
        get '/api/v2/roles/custom_action/echo', headers: @headers
        assert_response :created
      end
      with_ability(proc { can :echo, Role, id: -1 }) do
        get "/api/v2/roles/custom_action/echo/#{@role.id}", headers: @headers
        assert_response :forbidden
      end
    end
  end

  test 'MDA-060 an action receives current_user_id, request_url, remote_ip, request_verb and the bearer token' do
    get '/api/v2/roles/custom_action/echo?current_user_id=999&token=forged', headers: @headers
    body = response.parsed_body

    assert_equal @user.id, body['current_user_id']
    assert_equal @headers['Authorization'].delete_prefix('Bearer '), body['token']
    assert_equal 'GET', body['verb']
  end

  test 'MDA-061 a public action runs without a token and without a Token header' do
    get '/api/v2/roles/custom_action/open_door'

    assert_response :ok
    assert_nil response.headers['Token']
  end

  test "MDA-062 a public action never receives a client's current_user_id" do
    get '/api/v2/roles/custom_action/open_door?current_user_id=999'

    assert_equal({ 'current_user_id' => nil }, response.parsed_body)
  end

  test 'MDA-063 an unknown action answers 404 Not found' do
    get '/api/v2/roles/custom_action/nope', headers: @headers
    assert_response :not_found
    assert_equal({ 'error' => 'Not found' }, response.parsed_body)
    get '/api/v2/roles?do=nope', headers: @headers
    assert_response :not_found
  end

  test 'MDA-064 only methods of the endpoint class and its modules are actions' do
    %w[validate_request to_json result instance_variables definitions hash].each do |name|
      get "/api/v2/roles/custom_action/#{name}", headers: @headers
      assert_response :not_found, name
    end
    post '/api/v2/roles/custom_action/result=', headers: @headers
    assert_response :not_found

    get '/api/v2/roles/custom_action/print_label?barcode=B1', headers: @headers
    assert_equal({ 'printed' => 'B1' }, response.parsed_body)
  end

  test 'MDA-073 desc is documentation only: NonCrudEndpoints has no validate_request' do
    assert_not NonCrudEndpoints.method_defined?(:validate_request)
    Endpoints::Role.desc 'Role', :echo, { get: { summary: 'Echo' } }
    assert_equal({ get: { summary: 'Echo' } }, NonCrudEndpoints.definitions['Role'][:echo])
  ensure
    NonCrudEndpoints.definitions.delete('Role')
  end

  test 'MDA-074 no sample endpoint ships with the gem' do
    assert_not File.exist?(File.expand_path('../../../app/models/endpoints/test_api.rb', __dir__))
    assert_not Object.const_defined?(:TestApi)
    get '/api/v2/test_api/custom_action/test', headers: @headers
    assert_response :not_found
  end
end
