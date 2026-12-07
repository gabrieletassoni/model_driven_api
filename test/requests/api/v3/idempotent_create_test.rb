require "test_helper"

# Same creation-key contract as v2 (test/requests/api/v2/idempotent_create_test.rb), with
# JSON:API envelopes.
class ApiV3IdempotentCreateTest < ActionDispatch::IntegrationTest
  setup do
    @headers = auth_headers_for(create_user)
    Role.define_singleton_method(:creation_key) { %i[name] }
  end

  teardown do
    Role.singleton_class.send(:remove_method, :creation_key)
  end

  def post_role(name)
    post "/api/v3/roles", params: {data: {type: "roles", attributes: {name: name}}}.to_json, headers: @headers
  end

  test "returns the existing resource with 200 when the key already exists, creating nothing" do
    existing = create_role(name: "planner")

    assert_no_difference("Role.count") { post_role("planner") }
    assert_response :ok
    assert_equal existing.id.to_s, JSON.parse(response.body)["data"]["id"]
  end
end
