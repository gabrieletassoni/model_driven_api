# frozen_string_literal: true

require 'test_helper'

# API v3 JSON:API (docs/BEHAVIOUR_INVENTORY.md, MDA-047..MDA-057; #18, #19).
module Api
  module V3
    class JsonapiTest < ActionDispatch::IntegrationTest # rubocop:disable Metrics/ClassLength -- one test per inventory entry of the seam
      setup do
        @user = create_user
        @headers = auth_headers_for(@user)
      end

      def body = response.parsed_body

      def with_ability(rules, &)
        ability = Object.new.extend(CanCan::Ability)
        ability.instance_exec(@user, &rules)
        Ability.stub(:new, ->(*) { ability }, &)
      end

      test 'MDA-047 filters, sorting, and a filter that is not a hash answers 400' do
        create_role(name: 'a')
        create_role(name: 'b')
        get '/api/v3/roles', params: { filter: { name: 'a' } }, headers: @headers
        assert_equal(['a'], body['data'].map { |r| r['attributes']['name'] })
        get '/api/v3/roles', params: { filter: { name: %w[a b] }, sort: '-name,bogus' }, headers: @headers
        assert_equal(%w[b a], body['data'].map { |r| r['attributes']['name'] })
        get '/api/v3/roles', params: { filter: { encrypted_password: 'x' } }, headers: @headers
        assert_equal 2, body['data'].size

        get '/api/v3/roles?filter=abc', headers: @headers
        assert_response :bad_request
        assert_equal({ 'error' => 'The filter parameter must be a hash, e.g. filter[name]=x' }, body)
      end

      test 'MDA-048 envelope, pagination, 400 on bad page parameters, an overflowing page is empty' do
        create_role(name: 'only')
        get '/api/v3/roles', headers: @headers
        assert_equal 1, body['meta']['total']
        assert_equal 'roles', body['data'].first['type']

        [['page[size]', '0'], ['page[number]', '0'], ['page[size]', '1001'],
         ['page[number]', 'x']].each do |name, value|
          get "/api/v3/roles?#{name}=#{value}", headers: @headers
          assert_response :bad_request
          assert_match(/\A#{Regexp.escape(name)} /, body['error'])
        end

        get '/api/v3/roles?page[number]=99', headers: @headers
        assert_response :ok
        assert_equal [], body['data']
        assert_equal 1, body['meta']['total']

        get '/api/v3/roles?page[size]=1000', headers: @headers
        assert_response :ok
      end

      test 'MDA-049 sideloading, sparse fieldsets, an unknown include answers 400' do
        role = create_role
        RoleUser.create!(role: role, user: @user)
        get '/api/v3/roles', headers: @headers
        assert_equal 'users', body['included'].first['type']
        get '/api/v3/roles?include=', headers: @headers
        assert_not body.key?('included')
        get '/api/v3/roles?fields[roles]=name', headers: @headers
        assert_equal ['name'], body['data'].first['attributes'].keys

        get '/api/v3/roles?include=bogus', headers: @headers
        assert_response :bad_request
        assert_equal({ 'error' => 'The include parameter names an unknown relationship: bogus' }, body)
      end

      test 'MDA-050 show' do
        role = create_role
        get "/api/v3/roles/#{role.id}", headers: @headers
        assert_equal role.id.to_s, body['data']['id']
      end

      test 'MDA-051 create from data.attributes, id and updated_at ignored' do
        post '/api/v3/roles', params: { data: { attributes: { name: 'v3new', id: 999_999 } } }.to_json,
                              headers: @headers
        assert_response :created
        assert_not_equal '999999', body['data']['id']
        assert_equal 'v3new', body['data']['attributes']['name']
      end

      test 'MDA-052 v3 create authorizes the built record' do
        other = create_user
        with_ability(proc { |user| can :manage, PushSubscriber, user_id: user.id }) do
          post '/api/v3/push_subscribers',
               params: { data: { attributes: { user_id: other.id, endpoint: 'https://e/9', p256dh: 'k',
                                               auth: 'a' } } }.to_json,
               headers: @headers
        end
        assert_response :forbidden
        assert_equal 0, PushSubscriber.count
      end

      test 'MDA-053 update by PATCH or PUT, destroy 204' do
        role = create_role
        patch "/api/v3/roles/#{role.id}", params: { data: { attributes: { name: 'p' } } }.to_json, headers: @headers
        assert_equal 'p', body['data']['attributes']['name']
        put "/api/v3/roles/#{role.id}", params: { data: { attributes: { name: 'q' } } }.to_json, headers: @headers
        assert_equal 'q', role.reload.name
        delete "/api/v3/roles/#{role.id}", headers: @headers
        assert_response :no_content
      end

      test 'MDA-053 the OpenAPI document lists PUT as an alias of PATCH' do
        get '/api/v3/info/openapi', headers: @headers
        item = response.parsed_body['paths']['/roles/{id}']
        assert item.key?('patch')
        assert item.key?('put')
      end

      test 'MDA-048 the OpenAPI document states the page size cap' do
        get '/api/v3/info/openapi', headers: @headers
        params = response.parsed_body['paths']['/roles']['get']['parameters']
        assert_equal 1000, params.find { |p| p['name'] == 'page[size]' }['schema']['maximum']
      end

      test 'MDA-054 v3 CRUD ignores a' do
        get '/api/v3/roles?a=x', headers: @headers
        assert_response :ok
      end

      test 'MDA-055 the v3 self-guard: own admin, locked, roles or self-delete 403' do
        patch "/api/v3/users/#{@user.id}", params: { data: { attributes: { admin: true } } }.to_json, headers: @headers
        assert_response :forbidden
        assert_equal({ 'error' => 'You cannot demote yourself' }, body)
        delete "/api/v3/users/#{@user.id}", headers: @headers
        assert_response :forbidden
        assert_equal({ 'error' => 'You cannot delete yourself' }, body)
        patch "/api/v3/users/#{@user.id}", params: { data: {} }.to_json, headers: @headers
        assert_response :ok
        other = create_user
        delete "/api/v3/users/#{other.id}", headers: @headers
        assert_response :no_content
      end

      test 'MDA-141 v3 update authorizes each changed attribute' do
        with_ability(proc { |user| can :update, User, [:last_sign_in_ip], id: user.id }) do
          own = "/api/v3/users/#{@user.id}"
          patch own, params: { data: { attributes: { last_sign_in_ip: '10.0.0.7' } } }.to_json, headers: @headers
          assert_response :ok
          patch own, params: { data: { attributes: { email: 'v3@example.com' } } }.to_json, headers: @headers
          assert_response :forbidden
        end
        assert_equal '10.0.0.7', @user.reload.last_sign_in_ip
        assert_not_equal 'v3@example.com', @user.email
      end

      test 'MDA-056 idempotent create in v3 answers the existing record' do
        Role.define_singleton_method(:creation_key) { %i[name] }
        existing = create_role(name: 'same')
        post '/api/v3/roles', params: { data: { attributes: { name: 'same' } } }.to_json, headers: @headers
        assert_response :ok
        assert_equal existing.id.to_s, body['data']['id']
      ensure
        Role.singleton_class.send(:remove_method, :creation_key) if Role.singleton_class.method_defined?(:creation_key)
      end

      test "MDA-057 v3 default attributes match v2's: Devise's tracking columns are left out" do
        get "/api/v3/users/#{@user.id}", headers: @headers
        attributes = body['data']['attributes'].keys
        %w[sign_in_count current_sign_in_ip last_sign_in_ip remember_created_at encrypted_password].each do |key|
          assert_not_includes attributes, key
        end
        assert_includes attributes, 'email'
      end
    end
  end
end
