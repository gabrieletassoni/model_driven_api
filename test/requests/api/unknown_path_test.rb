require "test_helper"

# A path that names no class at all reached the generic CRUD with a nil model and answered 500
# (NoMethodError on nil). It is a 404, like a path naming a class that isn't a model. Found while
# removing POST /api/v2|v3/auth/jwt (private ticket 5860), which now falls through to the catchall.
class ApiUnknownPathTest < ActionDispatch::IntegrationTest
  setup { @headers = auth_headers_for(create_user).merge("Content-Type" => "application/json") }

  %w[v2 v3].each do |version|
    test "answers 404 in #{version} for POST and GET" do
      post "/api/#{version}/no_such_things", params: {}.to_json, headers: @headers
      assert_response 404

      get "/api/#{version}/no_such_things", headers: @headers
      assert_response 404

      get "/api/#{version}/no_such_things/custom_action/anything", headers: @headers
      assert_response 404
    end
  end

  test "still lets the info endpoints that resolve no model through" do
    get "/api/v2/info/heartbeat", headers: @headers

    assert_response 200
  end
end
