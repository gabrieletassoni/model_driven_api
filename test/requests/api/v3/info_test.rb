require "test_helper"

class ApiV3InfoTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user)
  end

  def json = JSON.parse(response.body)

  # GET /api/v3/info/version

  test "MDA-096 GET /api/v3/info/version returns HTTP 200 without authentication" do
    get "/api/v3/info/version"
    assert_response :ok
  end

  test "MDA-096 GET /api/v3/info/version returns a version key" do
    get "/api/v3/info/version"
    assert json.key?("version")
  end

  # The host app's `version` file (Thecore release convention: CI builds and deploys when it
  # changes, and the image is `ADD . /app`, i.e. Rails.root) is the deployed version.
  test "MDA-096 GET /api/v3/info/version with a version file in the app root returns the host app's deployed version (v2 and v3)" do
    dir = Dir.mktmpdir
    File.write(File.join(dir, "version"), "3.23.20\n")
    Rails.stub(:root, Pathname.new(dir)) do
      get "/api/v3/info/version"
      assert_equal "3.23.20", JSON.parse(response.body)["version"]
      get "/api/v2/info/version"
      assert_equal "3.23.20", JSON.parse(response.body)["version"]
    end
  ensure
    FileUtils.remove_entry(dir)
  end

  test "MDA-096 GET /api/v3/info/version returns a null version, not a placeholder, when there is no version file" do
    Rails.stub(:root, Pathname.new(Dir.mktmpdir)) do
      get "/api/v3/info/version"
      assert_equal({"version" => nil}, JSON.parse(response.body))
    end
  end

  # GET /api/v3/info/heartbeat

  test "MDA-099 GET /api/v3/info/heartbeat returns HTTP 200 with valid token" do
    get "/api/v3/info/heartbeat", headers: @headers
    assert_response :ok
  end

  test "MDA-099 GET /api/v3/info/heartbeat returns 401 without token" do
    get "/api/v3/info/heartbeat"
    assert_response :unauthorized
  end

  # GET /api/v3/info/roles

  test "MDA-098 GET /api/v3/info/roles returns HTTP 200 with valid token" do
    get "/api/v3/info/roles", headers: @headers
    assert_response :ok
  end

  # GET /api/v3/info/swagger

  test "MDA-097 GET /api/v3/info/swagger returns HTTP 200 with a token" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    assert_response :ok
  end

  test "MDA-097 GET /api/v3/info/swagger returns a valid OpenAPI 3.0 object" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    assert_equal "3.0.0", json["openapi"]
  end

  test "MDA-097 GET /api/v3/info/swagger sets server URL to /api/v3" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    assert json["servers"].first["url"].end_with?("/api/v3")
  end

  test "MDA-097 GET /api/v3/info/swagger sets info.version to v3" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    assert_equal "v3", json["info"]["version"]
  end

  test "MDA-097 GET /api/v3/info/swagger documents the authenticate path" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    assert json["paths"].key?("/authenticate")
  end

  test "MDA-097 GET /api/v3/info/swagger documents role index with JSON:API collection schema" do
    create_role
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    role_index = json["paths"]["/roles"]["get"]
    assert_predicate role_index, :present?
    schema = role_index["responses"]["200"]["content"]["application/vnd.api+json"]["schema"]
    assert_equal "array", schema["properties"]["data"]["type"]
    assert_equal "integer", schema["properties"]["meta"]["properties"]["total"]["type"]
  end

  test "MDA-097 GET /api/v3/info/swagger documents role show with JSON:API single resource schema" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    role_show = json["paths"]["/roles/{id}"]["get"]
    assert_predicate role_show, :present?
    schema = role_show["responses"]["200"]["content"]["application/vnd.api+json"]["schema"]
    assert_equal "string", schema["properties"]["data"]["properties"]["id"]["type"]
    assert_equal "string", schema["properties"]["data"]["properties"]["type"]["type"]
  end

  test "MDA-097 GET /api/v3/info/swagger documents role destroy as 204 No Content" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    role_delete = json["paths"]["/roles/{id}"]["delete"]
    assert role_delete["responses"].key?("204")
  end

  test "MDA-097 GET /api/v3/info/swagger documents filter[field] query parameters on index" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    params = json["paths"]["/roles"]["get"]["parameters"].map { |p| p["name"] }
    assert_includes params, "filter[name]"
  end

  test "MDA-097 GET /api/v3/info/swagger documents page[number] and page[size] on index" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    params = json["paths"]["/roles"]["get"]["parameters"].map { |p| p["name"] }
    assert_includes params, "page[number]"
    assert_includes params, "page[size]"
  end

  test "MDA-097 GET /api/v3/info/swagger does not document a /roles/search path" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    refute_includes json["paths"].keys, "/roles/search"
  end

  test "MDA-097 GET /api/v3/info/swagger documents PUT on role as an alias of PATCH (MDA-053)" do
    get "/api/v3/info/swagger", headers: auth_headers_for(create_user)
    assert_includes json["paths"]["/roles/{id}"].keys, "put"
  end

  # GET /api/v3/info/openapi

  test "MDA-097 GET /api/v3/info/openapi returns the same spec as /swagger" do
    get "/api/v3/info/openapi", headers: auth_headers_for(create_user)
    assert_response :ok
    assert_equal "v3", json["info"]["version"]
  end
end
