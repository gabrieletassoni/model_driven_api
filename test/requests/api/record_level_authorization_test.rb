require "test_helper"

# Abilities with conditions (`can :manage, Thing, user_id: user.id` in mysensor, `can :read, Todo,
# todo_assignees: { user_id: user.id }` in myapp) must hold on the records themselves. CanCanCan
# ignores conditions when it authorizes a class, so every action that reads or writes records has
# to check the records (show, update_multi, destroy_multi) or scope the query (index). Abilities
# without conditions, such as the Role/Permission/Predicate ones and admins' `can :manage, :all`,
# match every record, so they see exactly what they saw before.
class ApiRecordLevelAuthorizationTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @other = create_user
    @headers = auth_headers_for(@user)
    @mine = create_push_subscriber(user: @user)
    @theirs = create_push_subscriber(user: @other)
    @my_role = create_role.tap { |r| RoleUser.create!(role: r, user: @user) }
    @shared_role = create_role.tap { |r| [@user, @other].each { |u| RoleUser.create!(role: r, user: u) } }
    @their_role = create_role.tap { |r| RoleUser.create!(role: r, user: @other) }

    @original_initialize = Ability.instance_method(:initialize)
    Ability.define_method(:initialize) do |u|
      return unless u
      can :manage, PushSubscriber, user_id: u.id # mysensor's shape
      can :read, Role, role_users: {user_id: u.id} # myapp's Todo shape: condition through an association
    end
  end

  teardown do
    Ability.define_method(:initialize, @original_initialize)
  end

  # ApiExceptionManagement maps AccessDenied to 403 in production only; here the exception itself
  # is the observable outcome.
  def without_exception_rendering(&block)
    Rails.application.stub(:env_config, Rails.application.env_config.merge("action_dispatch.show_exceptions" => :none), &block)
  end

  def ids(body)
    JSON.parse(body).map { |r| r["id"] }
  end

  # v2 show

  test "v2 show returns a record the conditions allow" do
    get "/api/v2/push_subscribers/#{@mine.id}", headers: @headers
    assert_response :ok
    assert_equal @mine.id, JSON.parse(response.body)["id"]
  end

  test "v2 show refuses a record the conditions do not allow" do
    without_exception_rendering do
      assert_raises(CanCan::AccessDenied) { get "/api/v2/push_subscribers/#{@theirs.id}", headers: @headers }
    end
  end

  test "v2 show refuses a record outside a condition through an association" do
    without_exception_rendering do
      assert_raises(CanCan::AccessDenied) { get "/api/v2/roles/#{@their_role.id}", headers: @headers }
    end
  end

  # v2 index

  test "v2 index lists only the records the conditions allow" do
    get "/api/v2/push_subscribers", headers: @headers
    assert_response :ok
    assert_equal [@mine.id], ids(response.body)
  end

  test "v2 index lists each record once through an association condition, with its total" do
    get "/api/v2/roles", params: {page: 1, per: 10}, headers: @headers
    assert_equal [@my_role.id, @shared_role.id].sort, ids(response.body).sort
    assert response.headers["Content-Range"].end_with?("/2")
  end

  test "v2 index still applies the Ransack query on top" do
    get "/api/v2/roles", params: {q: {id_eq: @shared_role.id}}, headers: @headers
    assert_equal [@shared_role.id], ids(response.body)
  end

  test "v2 index answers the empty-collection 404 when nothing is allowed" do
    get "/api/v2/roles", params: {q: {id_eq: @their_role.id}}, headers: @headers
    assert_response :not_found
    assert_equal [], JSON.parse(response.body)
  end

  # v2 update_multi and destroy_multi

  test "v2 update_multi and destroy_multi refuses, changing nothing, when one of the records is not allowed" do
    without_exception_rendering do
      assert_raises(CanCan::AccessDenied) do
        put "/api/v2/push_subscribers/#{@mine.id}/multi",
          params: {ids: "#{@mine.id},#{@theirs.id}", push_subscriber: {user_agent: "changed"}}.to_json, headers: @headers.merge("Content-Type" => "application/json")
      end
    end
    assert_equal ["Mozilla/5.0 TestBrowser"] * 2, [@mine.reload.user_agent, @theirs.reload.user_agent]
  end

  test "v2 update_multi and destroy_multi updates the records when all of them are allowed" do
    put "/api/v2/push_subscribers/#{@mine.id}/multi",
      params: {ids: @mine.id.to_s, push_subscriber: {user_agent: "changed"}}.to_json, headers: @headers.merge("Content-Type" => "application/json")
    assert_response :ok
    assert_equal "changed", @mine.reload.user_agent
  end

  test "v2 update_multi and destroy_multi refuses, destroying nothing, when one of the records is not allowed" do
    without_exception_rendering do
      assert_raises(CanCan::AccessDenied) do
        delete "/api/v2/push_subscribers/#{@mine.id}/multi?ids=#{@mine.id},#{@theirs.id}", headers: @headers
      end
    end
    assert_equal 2, PushSubscriber.where(id: [@mine.id, @theirs.id]).count
  end

  # v3 index

  test "v3 index lists only the records the conditions allow" do
    get "/api/v3/push_subscribers", headers: @headers
    assert_response :ok
    assert_equal [@mine.id], JSON.parse(response.body)["data"].map { |r| r["id"].to_i }
    assert_equal 1, JSON.parse(response.body).dig("meta", "total")
  end

  # with an ability without conditions (teardown restores the original Ability either way)

  test "with an ability without conditions keeps listing and reading every record" do
    Ability.define_method(:initialize) { |u| can(:manage, :all) if u }

    get "/api/v2/push_subscribers", headers: @headers
    assert_equal [@mine.id, @theirs.id].sort, ids(response.body).sort
    get "/api/v2/push_subscribers/#{@theirs.id}", headers: @headers
    assert_response :ok
  end
end
