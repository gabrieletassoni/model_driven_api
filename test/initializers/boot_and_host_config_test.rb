# frozen_string_literal: true

require 'test_helper'

# Boot-time invariants and host-wide configuration (docs/BEHAVIOUR_INVENTORY.md, MDA-132..MDA-137; #26).
class BootAndHostConfigTest < ActionDispatch::IntegrationTest
  def preflight(path, origin)
    process :options, path,
            headers: { 'Origin' => origin, 'Access-Control-Request-Method' => 'GET',
                       'Access-Control-Request-Headers' => 'authorization' }
  end

  test "MDA-132 the gem's migrations are appended and JSON:API bodies parse as JSON" do
    assert(Rails.application.config.paths['db/migrate'].any? do |path|
      path.include?(ModelDrivenApi::Engine.root.to_s)
    end ||
      ActiveRecord::Migrator.migrations_paths.any? { |path| path.include?(ModelDrivenApi::Engine.root.to_s) } ||
      Rails.root.to_s.start_with?(ModelDrivenApi::Engine.root.to_s))
    assert_equal :json_api, Mime::Type.lookup('application/vnd.api+json').to_sym
    post '/api/v3/roles', params: { data: { attributes: { name: 'parsed' } } }.to_json,
                          headers: auth_headers_for(create_user)
    assert_response :created
  end

  test 'MDA-133 the concerns are in place after boot' do
    assert_includes ApplicationRecord.singleton_methods, :ransackable_attributes
    assert User.include?(ModelDrivenApiUser)
    assert Role.include?(ModelDrivenApiRole)
    assert PushSubscriber.include?(ModelDrivenApiPushSubscriber)
    assert PushMessage.include?(ModelDrivenApiPushMessage)
    assert RoleUser.singleton_class.method_defined?(:json_attrs)
  end

  test 'MDA-134 CORS: any origin by default, only on /api, /cable and Active Storage, exposing Token' do
    preflight('/api/v2/info/version', 'https://fe.example.com')
    assert_equal 'https://fe.example.com', response.headers['Access-Control-Allow-Origin']
    assert_includes response.headers['Access-Control-Allow-Headers'].to_s.downcase, 'authorization'
    get '/api/v2/info/version', headers: { 'Origin' => 'https://fe.example.com' }
    assert_includes response.headers['Access-Control-Expose-Headers'].to_s.downcase, 'token'

    preflight('/rails/active_storage/blobs/redirect/x/file.pdf', 'https://fe.example.com')
    assert_equal 'https://fe.example.com', response.headers['Access-Control-Allow-Origin']

    preflight('/users/sign_in', 'https://fe.example.com')
    assert_nil response.headers['Access-Control-Allow-Origin']
  end

  test 'MDA-134 CORS: CORS_ORIGINS narrows the origins' do
    with_env('CORS_ORIGINS' => 'https://fe.example.com, https://other.example.com') do
      preflight('/api/v2/info/version', 'https://other.example.com')
      assert_equal 'https://other.example.com', response.headers['Access-Control-Allow-Origin']
      preflight('/api/v2/info/version', 'https://evil.example.com')
      assert_nil response.headers['Access-Control-Allow-Origin']
    end
  end

  test 'MDA-134 the CORS initializer prints nothing' do
    assert_no_match(/puts/, File.read(ModelDrivenApi::Engine.root.join('config/initializers/cors_api_thecore.rb')))
  end

  test 'MDA-135 JSON parameters are wrapped and the serializer prepends are installed' do
    assert_equal [:json], ActionController::Base._wrapper_options.format
    assert ActiveRecord::Base.ancestors.include?(AutoIncludeJson)
  end

  test "MDA-137 dropped json_attrs names are per-request state (CurrentAttributes, reset by Rails' executor)" do
    assert_operator ModelDrivenApi::Current, :<, ActiveSupport::CurrentAttributes
    ModelDrivenApi::Current.dropped_json_attrs = ['x']
    ModelDrivenApi::Current.reset # what the executor does to every CurrentAttributes when a request completes
    assert_empty Array(ModelDrivenApi::Current.dropped_json_attrs)
  end
end
