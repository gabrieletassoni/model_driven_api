require "test_helper"

# A model can declare a creation key (`self.creation_key`): the columns that identify a
# record its client generated. A POST whose key matches an existing record is a repeat of
# a creation that already happened (a client resending after a lost response), so it
# returns that record instead of creating a copy.
class Api::V2::IdempotentCreateTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user)
    Role.define_singleton_method(:creation_key) { %i[name] }
  end

  teardown do
    Role.singleton_class.send(:remove_method, :creation_key)
  end

  def post_role(name)
    post "/api/v2/roles", params: {role: {name: name}}.to_json, headers: @headers
  end

  test "returns the existing record with 200 when the key already exists, creating nothing" do
    post_role("planner")
    assert_response :created
    first_id = JSON.parse(response.body)["id"]

    assert_no_difference("Role.count") { post_role("planner") }
    assert_response :ok
    assert_equal first_id, JSON.parse(response.body)["id"]
  end

  test "ignores the repeated request's body: the existing record is returned unchanged" do
    LdapServer.define_singleton_method(:creation_key) { %i[host] }
    existing = LdapServer.create!(host: "ldap.example", base_dn: "dc=first")

    assert_no_difference("LdapServer.count") do
      post "/api/v2/ldap_servers", params: {ldap_server: {host: "ldap.example", base_dn: "dc=stale"}}.to_json,
        headers: @headers
    end

    assert_response :ok
    assert_equal "dc=first", JSON.parse(response.body)["base_dn"]
    assert_equal "dc=first", existing.reload.base_dn
  ensure
    LdapServer.singleton_class.send(:remove_method, :creation_key)
  end

  test "returns the existing record with 200 when a racing request inserted it after the check" do
    existing = create_role(name: "planner")
    lookups = 0
    original = Role.method(:find_by)
    # The racing request commits between this request's lookup and its insert: the lookup
    # sees nothing, the insert trips the unique index.
    racing_find_by = lambda do |*args|
      lookups += 1
      (lookups == 1) ? nil : original.call(*args)
    end

    Role.stub(:find_by, racing_find_by) do
      assert_no_difference("Role.count") { post_role("planner") }
    end
    assert_response :ok
    assert_equal existing.id, JSON.parse(response.body)["id"]
  end

  test "refuses with 403, creating nothing, when the caller cannot read the existing record" do
    create_role(name: "planner")
    ability = Object.new.extend(CanCan::Ability)
    ability.can :create, Role

    # ApiExceptionManagement maps AccessDenied to 403 in production only; here the
    # exception itself is the observable outcome, so let it reach the test.
    env_config = Rails.application.env_config.merge("action_dispatch.show_exceptions" => :none)

    Ability.stub(:new, ability) do
      Rails.application.stub(:env_config, env_config) do
        assert_raises(CanCan::AccessDenied) { post_role("planner") }
      end
    end
    assert_equal 1, Role.count
  end
end
