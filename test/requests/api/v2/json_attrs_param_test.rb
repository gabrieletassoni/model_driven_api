require "test_helper"

# `a` is the short alias of `json_attrs`, the serialization options (only, except, methods,
# include) a caller may send in place of the model's own. Anything but a hash answers 400 naming
# the parameter, in every environment, instead of a 500 (private ticket 6258).
class Api::V2::JsonAttrsParamTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user)
    create_role(name: "Reader")
  end

  test "MDA-107 answers 400 naming the parameter when a is not a hash" do
    get "/api/v2/roles", params: {a: "1"}, headers: @headers

    assert_response :bad_request
    assert_equal({"error" => "The a parameter must be a hash, e.g. a[only][]=id"}, JSON.parse(response.body))
  end

  test "MDA-107 answers 400 naming the parameter when json_attrs is not a hash" do
    get "/api/v2/roles", params: {json_attrs: "1"}, headers: @headers

    assert_response :bad_request
    assert_equal({"error" => "The json_attrs parameter must be a hash, e.g. json_attrs[only][]=id"}, JSON.parse(response.body))
  end

  test "MDA-107 answers 400 when a is an array" do
    get "/api/v2/roles?a[]=id", headers: @headers

    assert_response :bad_request
  end

  test "MDA-107 answers 400 on the users endpoint" do
    get "/api/v2/users", params: {a: "1"}, headers: @headers

    assert_response :bad_request
  end

  test "MDA-107 leaves a plain destroy alone, which never reads a" do
    role = Role.find_by!(name: "Reader")
    delete "/api/v2/roles/#{role.id}?a=1", headers: @headers

    assert_response :ok
    assert_equal false, Role.exists?(role.id)
  end

  test "MDA-107 answers 400 on show too" do
    role = Role.find_by!(name: "Reader")
    get "/api/v2/roles/#{role.id}", params: {a: "1"}, headers: @headers

    assert_response :bad_request
  end

  test "MDA-107 creates nothing when a create carries a scalar a" do
    assert_no_difference("Role.count") do
      post "/api/v2/roles?a=1", params: {role: {name: "Planner"}}.to_json, headers: @headers
    end
    assert_response :bad_request
  end

  test "MDA-107 changes nothing when an update carries a scalar a" do
    role = Role.find_by!(name: "Reader")
    put "/api/v2/roles/#{role.id}?a=1", params: {role: {name: "Writer"}}.to_json, headers: @headers

    assert_response :bad_request
    assert_equal "Reader", role.reload.name
  end

  test "MDA-107 serializes with a hash a as before" do
    get "/api/v2/roles?a[only][]=name", headers: @headers

    assert_response :ok
    assert_equal [{"name" => "Reader"}], JSON.parse(response.body)
  end

  test "MDA-107 serializes with a hash json_attrs as before" do
    get "/api/v2/roles?json_attrs[only][]=name", headers: @headers

    assert_response :ok
    assert_equal [{"name" => "Reader"}], JSON.parse(response.body)
  end

  test "MDA-107 ignores an empty a" do
    get "/api/v2/roles?a=", headers: @headers

    assert_response :ok
  end

  test "MDA-107 still ignores unknown parameters" do
    get "/api/v2/roles", params: {b: "1"}, headers: @headers

    assert_response :ok
    assert_equal ["Reader"], JSON.parse(response.body).map { |role| role["name"] }
  end

  test "MDA-107 leaves v3 standard actions alone, which never read a" do
    get "/api/v3/roles", params: {a: "1"}, headers: @headers

    assert_response :ok
  end

  test "MDA-107 answers 400 on custom actions, v2 and v3, which serialize through json_attrs" do
    get "/api/v2/push_subscribers/custom_action/vapid_public_key", params: {a: "1"}
    assert_response :bad_request

    get "/api/v3/push_subscribers/custom_action/vapid_public_key", params: {a: "1"}
    assert_response :bad_request
  end
end
