require "test_helper"

# The serialization options a client sends in the query string (`a`, alias `json_attrs`) follow
# the security conventions of private ticket 6285: they can read what a developer exposed, never run
# a side effect nobody exposed, never bring back an attribute the model hides. A rejected name is
# dropped and the response stays 200.
class Api::V2::RequestJsonAttrsRequestTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user)
    @role = create_role(name: "Reader")
  end

  def body = JSON.parse(response.body)

  test "MDA-110 never runs destroy named in a[methods]" do
    get "/api/v2/roles/#{@role.id}", params: {a: {only: %w[id], methods: %w[destroy]}}, headers: @headers

    assert_response :ok
    assert_equal({"id" => @role.id}, body)
    assert_equal true, Role.exists?(@role.id)
  end

  test "MDA-110 never runs destroy named as an include" do
    get "/api/v2/roles/#{@role.id}", params: {a: {only: %w[id], include: {destroy: {only: %w[id]}}}}, headers: @headers

    assert_response :ok
    assert_equal({"id" => @role.id}, body)
    assert_equal true, Role.exists?(@role.id)
  end

  test "MDA-110 never runs destroy from the index either" do
    get "/api/v2/roles", params: {a: {only: %w[id], methods: %w[destroy]}}, headers: @headers

    assert_response :ok
    assert_equal [{"id" => @role.id}], body
    assert_equal 1, Role.count
  end

  test "MDA-110 does not serve framework methods such as attributes" do
    get "/api/v2/users/#{@user.id}", params: {a: {only: %w[id], methods: %w[attributes]}}, headers: @headers

    assert_response :ok
    assert_equal({"id" => @user.id}, body)
  end

  test "MDA-112 still serves columns and real associations the client asks for" do
    @user.roles << @role
    get "/api/v2/users/#{@user.id}", params: {a: {only: %w[id email], include: {roles: {only: %w[name]}}}},
      headers: @headers

    assert_equal({"id" => @user.id, "email" => @user.email, "roles" => [{"name" => "Reader"}]}, body)
  end

  test "MDA-110 applies the same rules to the record an update renders" do
    put "/api/v2/roles/#{@role.id}", params: {role: {name: "Editor"}, a: {only: %w[id name], methods: %w[destroy]}},
      headers: @headers, as: :json

    assert_response :ok
    assert_equal({"id" => @role.id, "name" => "Editor"}, body)
    assert_equal true, Role.exists?(@role.id)
  end
end
