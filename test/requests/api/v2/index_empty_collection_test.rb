require "test_helper"

# Pins a deliberate, long-standing v2 contract (not a bug): an index returning no records
# answers 404 with an empty JSON array; `always_ok` (added in 22d54f3) opts out and answers
# 200. Clients branch on this, so changing the default is a breaking API change. v3 always
# answers 200 with {"data":[],"meta":{"total":0}}.
class Api::V2::IndexEmptyCollectionTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user)
    Role.delete_all
  end

  test "answers 404 with an empty array by default" do
    get "/api/v2/roles", headers: @headers
    assert_response :not_found
    assert_equal [], JSON.parse(response.body)
  end

  test "answers 200 with an empty array when always_ok is passed" do
    get "/api/v2/roles", params: {always_ok: true}, headers: @headers
    assert_response :ok
    assert_equal [], JSON.parse(response.body)
  end

  test "answers 200 when there are records" do
    create_role
    get "/api/v2/roles", headers: @headers
    assert_response :ok
  end
end
