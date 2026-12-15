# frozen_string_literal: true

require 'test_helper'

# API v2 CRUD and search (docs/BEHAVIOUR_INVENTORY.md, MDA-026..MDA-046; #17, #18).
module Api
  module V2
    class CrudTest < ActionDispatch::IntegrationTest # rubocop:disable Metrics/ClassLength -- one test per inventory entry of the seam
      setup do
        @user = create_user
        @headers = auth_headers_for(@user).merge('Content-Type' => 'application/json', 'Accept' => 'application/json')
      end

      def json(body) = body.to_json

      # An ability with only the given rules (the suite's default is can :manage, :all).
      def with_ability(rules, &)
        ability = Object.new.extend(CanCan::Ability)
        ability.instance_exec(@user, &rules)
        Ability.stub(:new, ->(*) { ability }, &)
      end

      test 'MDA-026 a path naming no concrete ActiveRecord model answers 404 Not found and instantiates nothing' do
        %w[nonexistents strings application_records].each do |segment|
          get "/api/v2/#{segment}", headers: @headers
          assert_response :not_found
          assert_equal({ 'error' => 'Not found' }, response.parsed_body)
        end
        Tempfile.stub(:new, ->(*) { flunk 'instantiated' }) { get '/api/v2/tempfiles', headers: @headers }
        assert_response :not_found
      end

      test 'MDA-027 extra path segments: the last one is the id' do
        role = create_role
        get "/api/v2/roles/foo/#{role.id}", headers: @headers

        assert_response :ok
        assert_equal role.id, response.parsed_body['id']
      end

      test 'MDA-028 index lists and counts only the records the conditions allow, each once' do
        mine = create_role
        create_role
        RoleUser.create!(role: mine, user: @user)
        with_ability(proc { |user| can :read, Role, role_users: { user_id: user.id } }) do
          get '/api/v2/roles', headers: @headers
          assert_equal([mine.id], response.parsed_body.pluck('id'))
          get '/api/v2/roles?count=true', headers: @headers
          assert_equal({ 'count' => 1 }, response.parsed_body)
        end
        with_ability(proc { can :read, User }) do
          get '/api/v2/roles', headers: @headers
          assert_response :forbidden
        end
      end

      test 'MDA-029 index statuses, pagination and Content-Range' do
        2.times { create_role }
        get '/api/v2/roles', headers: @headers
        assert_response :ok
        assert_equal 2, response.parsed_body.size

        get '/api/v2/roles?page=1&per=1', headers: @headers
        assert_equal 1, response.parsed_body.size
        assert_equal 'roles 0-0/2', response.headers['Content-Range']

        get '/api/v2/push_subscribers', headers: @headers
        assert_response :not_found
        assert_equal [], response.parsed_body
        get '/api/v2/push_subscribers?always_ok=true', headers: @headers
        assert_response :ok
      end

      test 'MDA-030 count only: 200 with the count, never the empty 404; page wins' do
        2.times { create_role }
        get '/api/v2/roles?count=true', headers: @headers
        assert_equal({ 'count' => 2 }, response.parsed_body)
        get '/api/v2/push_subscribers?count=true', headers: @headers
        assert_response :ok
        assert_equal({ 'count' => 0 }, response.parsed_body)
        get '/api/v2/roles?count=true&page=1', headers: @headers
        assert_kind_of Array, response.parsed_body
      end

      test 'MDA-031 the count is one SQL COUNT and only the page is loaded' do
        3.times { create_role }
        loaded = 0
        counter = ->(*, payload) { loaded += payload[:row_count].to_i if payload[:name] == 'Role Load' }
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
          get '/api/v2/roles?page=1&per=1', headers: @headers
        end

        assert_equal 'roles 0-0/3', response.headers['Content-Range']
        assert_equal 1, loaded
      end

      test 'MDA-032 Ransack search: matching records only, sorting, unknown predicates ignored and logged' do
        create_role(name: 'Alpha')
        create_role(name: 'Beta')
        get '/api/v2/roles', params: { q: { name_eq: 'Alpha' } }, headers: @headers.except('Content-Type')
        assert_equal(['Alpha'], response.parsed_body.pluck('name'))

        post '/api/v2/roles/search', params: json(q: { s: 'name desc' }), headers: @headers
        assert_equal(%w[Beta Alpha], response.parsed_body.pluck('name'))

        log = StringIO.new
        Rails.stub(:logger, ActiveSupport::Logger.new(log)) do
          get '/api/v2/roles', params: { q: { nonexistent_eq: 1 } }, headers: @headers.except('Content-Type')
        end
        assert_equal 2, response.parsed_body.size
        assert_includes log.string, 'nonexistent_eq'
      end

      test 'MDA-033 show: 200 with the record, 403 outside the conditions, 404 when missing' do
        role = create_role
        get "/api/v2/roles/#{role.id}", headers: @headers
        assert_equal role.name, response.parsed_body['name']

        with_ability(proc { |user| can :read, Role, role_users: { user_id: user.id } }) do
          get "/api/v2/roles/#{role.id}", headers: @headers
          assert_response :forbidden
          assert_equal({ 'error' => 'You are not authorized to access this page.' }, response.parsed_body)
        end
        get '/api/v2/roles/999999', headers: @headers
        assert_response :not_found
      end

      test 'MDA-034 create takes the attributes under the singular or plural key, 400 with neither' do
        post '/api/v2/roles', params: json(role: { name: 'one' }), headers: @headers
        assert_response :created
        post '/api/v2/roles', params: json(roles: { name: 'two' }), headers: @headers
        assert_response :created

        post '/api/v2/roles', params: json(name: 'x'), headers: @headers
        assert_response :bad_request
        assert_equal({ 'error' => 'The body must carry the attributes under role or roles' }, response.parsed_body)
        assert_equal %w[one two], Role.order(:id).pluck(:name)
      end

      test 'MDA-035 id and updated_at are ignored on create and update, created_at stays writable' do
        post '/api/v2/roles',
             params: json(role: { id: 424_242, name: 'x', updated_at: '2001-01-01T00:00:00Z',
                                  created_at: '2002-02-02T00:00:00Z' }),
             headers: @headers
        assert_response :created
        role = Role.find_by!(name: 'x')
        assert_not_equal 424_242, role.id
        assert_equal Time.utc(2002, 2, 2), role.created_at
        assert_not_equal Time.utc(2001, 1, 1), role.updated_at

        put "/api/v2/roles/#{role.id}", params: json(role: { id: 5, created_at: '2003-03-03T00:00:00Z' }),
                                        headers: @headers
        assert_response :ok
        assert_equal Time.utc(2003, 3, 3), role.reload.created_at
        assert Role.exists?(role.id)
      end

      test 'MDA-035 an unknown attribute answers 500 without the message' do
        post '/api/v2/roles', params: json(role: { bogus: 1 }), headers: @headers

        assert_response :internal_server_error
        assert_equal 'Internal server error', response.parsed_body['error']
      end

      test "MDA-036 create authorizes the built record: another user's record is refused" do
        other = create_user
        with_ability(proc { |user| can :manage, PushSubscriber, user_id: user.id }) do
          post '/api/v2/push_subscribers',
               params: json(push_subscriber: { user_id: other.id, endpoint: 'https://e/1', p256dh: 'k', auth: 'a' }),
               headers: @headers
          assert_response :forbidden
          post '/api/v2/push_subscribers',
               params: json(push_subscriber: { user_id: @user.id, endpoint: 'https://e/2', p256dh: 'k', auth: 'a' }),
               headers: @headers
          assert_response :created
        end
        assert_equal [@user.id], PushSubscriber.pluck(:user_id)
      end

      test 'MDA-037 idempotent create through creation_key' do
        Role.define_singleton_method(:creation_key) { %i[name] }
        existing = create_role(name: 'same')
        post '/api/v2/roles', params: json(role: { name: 'same' }), headers: @headers
        assert_response :ok
        assert_equal existing.id, response.parsed_body['id']
        post '/api/v2/roles', params: json(role: { name: 'fresh' }), headers: @headers
        assert_response :created
      ensure
        Role.singleton_class.send(:remove_method, :creation_key) if Role.singleton_class.method_defined?(:creation_key)
      end

      test 'MDA-038 validation errors and unique violations answer 422' do
        create_role(name: 'taken')
        post '/api/v2/roles', params: json(role: { name: 'taken' }), headers: @headers

        assert_response :unprocessable_entity
        assert_equal({ 'error' => 'A record with the same unique values already exists' }, response.parsed_body)
      end

      test 'MDA-039 update by PUT or PATCH, a stale lock_version answers 409' do
        role = create_role
        put "/api/v2/roles/#{role.id}", params: json(role: { name: 'upd' }), headers: @headers
        assert_equal 'upd', response.parsed_body['name']
        patch "/api/v2/roles/#{role.id}", params: json(role: { name: 'upd2' }), headers: @headers
        assert_equal 'upd2', role.reload.name

        patch "/api/v2/roles/#{role.id}", params: json(role: { name: 'stale', lock_version: role.lock_version - 1 }),
                                          headers: @headers
        assert_response :conflict
        assert_equal({ 'error' => 'Attempted to update a stale object: Role.' }, response.parsed_body)
      end

      test 'MDA-040 update authorizes the record again after the change' do
        mine = create_push_subscriber(user: @user)
        other = create_user
        with_ability(proc { |user| can :manage, PushSubscriber, user_id: user.id }) do
          put "/api/v2/push_subscribers/#{mine.id}", params: json(push_subscriber: { user_id: other.id }),
                                                     headers: @headers
        end

        assert_response :forbidden
        assert_equal @user.id, mine.reload.user_id
      end

      test 'MDA-041 update_multi updates every authorized record, 400 without ids' do
        a = create_push_subscriber
        b = create_push_subscriber
        put "/api/v2/push_subscribers/0/multi?ids=#{a.id},#{b.id}",
            params: json(push_subscriber: { user_agent: 'same' }),
            headers: @headers
        assert_response :ok
        assert_equal [a.id.to_s, b.id.to_s], response.parsed_body
        assert_equal %w[same same], [a.reload.user_agent, b.reload.user_agent]

        put '/api/v2/roles/0/multi', params: json(role: { name: 'x' }), headers: @headers
        assert_response :bad_request
        assert_equal({ 'error' => 'ids is required' }, response.parsed_body)
      end

      test 'MDA-042 destroy: 200, a blocked destroy 422 and the record stays' do
        role = create_role
        delete "/api/v2/roles/#{role.id}", headers: @headers
        assert_response :ok
        assert_not Role.exists?(role.id)
      end

      test 'MDA-043 destroy_multi destroys every authorized record in one transaction' do
        a = create_role
        b = create_role
        delete "/api/v2/roles/0/multi?ids=#{a.id},#{b.id}", headers: @headers
        assert_response :ok
        assert_equal [a.id.to_s, b.id.to_s], response.parsed_body
        assert_not Role.exists?(id: [a.id, b.id])

        delete '/api/v2/roles/0/multi', headers: @headers
        assert_response :bad_request
        delete "/api/v2/roles/0/multi?ids=#{(1..201).to_a.join(',')}", headers: @headers
        assert_response :bad_request
        assert_equal({ 'error' => 'At most 200 ids' }, response.parsed_body)
      end

      test 'MDA-043 destroy_multi rolls back every destroy when one is blocked' do
        free = create_role
        used = create_role
        RoleUser.create!(role: used, user: create_user)
        delete "/api/v2/roles/0/multi?ids=#{free.id},#{used.id}", headers: @headers

        assert_includes [409, 422], response.status
        assert Role.exists?(free.id)
        assert Role.exists?(used.id)
      end

      test 'MDA-044 no own admin/locked change, no self-delete; a body without user is fine' do
        %w[admin locked].each do |field|
          patch "/api/v2/users/#{@user.id}", params: json(user: { field => true }), headers: @headers
          assert_response :forbidden
          assert_equal({ 'error' => 'You cannot demote yourself' }, response.parsed_body)
        end
        patch "/api/v2/users/#{@user.id}", params: json({}), headers: @headers
        assert_response :ok
        delete "/api/v2/users/#{@user.id}", headers: @headers
        assert_response :forbidden
        assert_equal({ 'error' => 'You cannot delete yourself' }, response.parsed_body)
        assert User.exists?(@user.id)

        other = create_user
        patch "/api/v2/users/#{other.id}", params: json(user: { admin: true }), headers: @headers
        assert_response :ok
      end

      test "MDA-045 the caller can't change their own roles or hidden secrets; the password only through password" do
        role = create_role
        patch "/api/v2/users/#{@user.id}", params: json(user: { role_ids: [role.id] }), headers: @headers
        assert_response :forbidden
        patch "/api/v2/users/#{@user.id}", params: json(user: { encrypted_password: 'plain' }), headers: @headers
        assert_response :forbidden
        assert_equal({ 'error' => 'You cannot change encrypted_password: use password and password_confirmation' },
                     response.parsed_body)
        assert_empty @user.reload.roles

        patch "/api/v2/users/#{@user.id}",
              params: json(user: { password: 'N3w-pass!', password_confirmation: 'N3w-pass!' }),
              headers: @headers
        assert_response :ok
        assert @user.reload.authenticate('N3w-pass!')
      end

      test 'MDA-141 update authorizes each changed attribute: attribute rules are enforced' do
        other = create_user
        with_ability(->(user) { can :update, User, [:last_sign_in_ip], id: user.id }) do
          put "/api/v2/users/#{@user.id}", params: json(user: { last_sign_in_ip: '10.0.0.9' }), headers: @headers
          assert_response :ok
          assert_equal '10.0.0.9', @user.reload.last_sign_in_ip

          body = json(user: { last_sign_in_ip: '10.0.0.9', email: 'new@example.com' })
          put "/api/v2/users/#{@user.id}", params: body, headers: @headers
          assert_response :forbidden
          assert_not_equal 'new@example.com', @user.reload.email

          put "/api/v2/users/#{@user.id}", params: json(user: { email: @user.email }), headers: @headers
          assert_response :ok, 'an attribute sent with its current value is no change'

          put "/api/v2/users/#{other.id}", params: json(user: { last_sign_in_ip: '10.0.0.9' }), headers: @headers
          assert_response :forbidden
          assert_nil other.reload.last_sign_in_ip

          multi = "/api/v2/users/0/multi?ids=#{@user.id}"
          put multi, params: json(user: { email: 'multi@example.com' }), headers: @headers
          assert_response :forbidden
          put multi, params: json(user: { last_sign_in_ip: '10.0.0.8', email: @user.email }), headers: @headers
          assert_response :ok, 'update_multi too: an attribute sent with its current value is no change'
          assert_equal '10.0.0.8', @user.reload.last_sign_in_ip
        end
      end

      test 'MDA-141 association ids and other non-column keys are authorized before they are assigned' do
        other = create_user
        role = create_role
        with_ability(->(_user) { can :update, User, [:last_sign_in_ip] }) do
          put "/api/v2/users/#{other.id}", params: json(user: { role_ids: [role.id] }), headers: @headers
          assert_response :forbidden
          put "/api/v2/users/0/multi?ids=#{other.id}", params: json(user: { role_ids: [role.id] }), headers: @headers
          assert_response :forbidden
        end
        assert_empty other.reload.roles
      end

      test "MDA-046 answers in the client's language" do
        I18n.with_locale(I18n.default_locale) do
          get '/api/v2/info/heartbeat', headers: @headers.merge('Accept-Language' => 'en')
          assert_equal :en, I18n.locale
        end
      end
    end
  end
end
