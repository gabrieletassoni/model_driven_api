require "test_helper"

class ApiV3RolesTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user)
  end

  def json = JSON.parse(response.body)

  # GET /api/v3/roles

  test "GET /api/v3/roles returns HTTP 200" do
    3.times { create_role }
    get "/api/v3/roles", headers: @headers
    assert_response :ok
  end

  test "GET /api/v3/roles returns a JSON:API compliant envelope" do
    3.times { create_role }
    get "/api/v3/roles", headers: @headers
    assert json.key?("data")
    assert_kind_of Array, json["data"]
  end

  test "GET /api/v3/roles returns resource objects with correct type" do
    3.times { create_role }
    get "/api/v3/roles", headers: @headers
    assert_equal "roles", json["data"].first["type"]
  end

  test "GET /api/v3/roles returns attributes from json_attrs" do
    3.times { create_role }
    get "/api/v3/roles", headers: @headers
    attrs = json["data"].first["attributes"]
    assert attrs.key?("name")
  end

  test "GET /api/v3/roles returns all 3 records" do
    3.times { create_role }
    get "/api/v3/roles", headers: @headers
    assert_equal 3, json["data"].length
  end

  test "GET /api/v3/roles with pagination returns page[number] and page[size] subsets" do
    3.times { create_role }
    get "/api/v3/roles", params: {"page[number]" => 1, "page[size]" => 2}, headers: @headers
    assert_equal 2, json["data"].length
    assert json.key?("meta")
    assert json["meta"].key?("total")
  end

  test "GET /api/v3/roles with filtering filters by field value" do
    3.times { create_role }
    create_role(name: "Needle")
    get "/api/v3/roles", params: {"filter[name]" => "Needle"}, headers: @headers
    assert_equal 1, json["data"].length
    assert_equal "Needle", json["data"].first["attributes"]["name"]
  end

  test "GET /api/v3/roles with sorting sorts ascending" do
    3.times { create_role }
    get "/api/v3/roles", params: {sort: "name"}, headers: @headers
    names = json["data"].map { |d| d["attributes"]["name"] }
    assert_equal names.sort, names
  end

  test "GET /api/v3/roles with sorting sorts descending with - prefix" do
    3.times { create_role }
    get "/api/v3/roles", params: {sort: "-name"}, headers: @headers
    names = json["data"].map { |d| d["attributes"]["name"] }
    assert_equal names.sort.reverse, names
  end

  test "GET /api/v3/roles with sparse fieldsets returns only requested fields when fields[roles]=name" do
    3.times { create_role }
    get "/api/v3/roles", params: {"fields[roles]" => "name"}, headers: @headers
    attrs = json["data"].first["attributes"]
    assert attrs.key?("name")
    assert_equal ["name"], attrs.keys
  end

  # GET /api/v3/roles/:id

  test "GET /api/v3/roles/:id returns HTTP 200" do
    role = create_role(name: "Specific")
    get "/api/v3/roles/#{role.id}", headers: @headers
    assert_response :ok
  end

  test "GET /api/v3/roles/:id returns a single JSON:API resource object" do
    role = create_role(name: "Specific")
    get "/api/v3/roles/#{role.id}", headers: @headers
    assert_equal "roles", json["data"]["type"]
    assert_equal role.id.to_s, json["data"]["id"]
    assert_equal "Specific", json["data"]["attributes"]["name"]
  end

  def role_with_member
    role = create_role(name: "Specific")
    member = create_user
    role.users << member
    [role, member]
  end

  test "GET /api/v3/roles/:id with default sideloading from json_attrs[:include] includes a relationships.users key by default" do
    role, _member = role_with_member
    get "/api/v3/roles/#{role.id}", headers: @headers
    assert json["data"]["relationships"].key?("users")
  end

  test "GET /api/v3/roles/:id with default sideloading from json_attrs[:include] sideloads users in the included array by default" do
    role, _member = role_with_member
    get "/api/v3/roles/#{role.id}", headers: @headers
    assert json.key?("included")
    included_types = json["included"].map { |r| r["type"] }
    assert_includes included_types, "users"
  end

  test "GET /api/v3/roles/:id with default sideloading from json_attrs[:include] sideloaded users expose only id (per nested only: [:id] spec)" do
    role, member = role_with_member
    get "/api/v3/roles/#{role.id}", headers: @headers
    included_user = json["included"].find { |r| r["type"] == "users" }
    assert_empty included_user["attributes"].to_h
    assert_equal member.id.to_s, included_user["id"]
  end

  test "GET /api/v3/roles/:id with ?include= override suppresses sideloading when ?include= is empty" do
    role, _member = role_with_member
    get "/api/v3/roles/#{role.id}", params: {include: ""}, headers: @headers
    refute json.key?("included")
  end

  # POST /api/v3/roles

  def create_payload = {data: {type: "roles", attributes: {name: "Created"}}}

  test "POST /api/v3/roles returns HTTP 201" do
    post "/api/v3/roles", params: create_payload.to_json, headers: @headers
    assert_response :created
  end

  test "POST /api/v3/roles creates the record" do
    assert_difference("Role.count", 1) do
      post "/api/v3/roles", params: create_payload.to_json, headers: @headers
    end
  end

  test "POST /api/v3/roles returns the created resource as JSON:API" do
    post "/api/v3/roles", params: create_payload.to_json, headers: @headers
    assert_equal "roles", json["data"]["type"]
    assert_equal "Created", json["data"]["attributes"]["name"]
  end

  # PATCH /api/v3/roles/:id

  def update_payload(role) = {data: {type: "roles", id: role.id.to_s, attributes: {name: "Updated"}}}

  test "PATCH /api/v3/roles/:id returns HTTP 200" do
    role = create_role(name: "Old")
    patch "/api/v3/roles/#{role.id}", params: update_payload(role).to_json, headers: @headers
    assert_response :ok
  end

  test "PATCH /api/v3/roles/:id updates the record" do
    role = create_role(name: "Old")
    patch "/api/v3/roles/#{role.id}", params: update_payload(role).to_json, headers: @headers
    assert_equal "Updated", role.reload.name
  end

  test "PATCH /api/v3/roles/:id returns the updated resource as JSON:API" do
    role = create_role(name: "Old")
    patch "/api/v3/roles/#{role.id}", params: update_payload(role).to_json, headers: @headers
    assert_equal "Updated", json["data"]["attributes"]["name"]
  end

  # DELETE /api/v3/roles/:id

  test "DELETE /api/v3/roles/:id returns HTTP 204" do
    role = create_role
    delete "/api/v3/roles/#{role.id}", headers: @headers
    assert_response :no_content
  end

  test "DELETE /api/v3/roles/:id destroys the record" do
    role = create_role
    assert_difference("Role.count", -1) do
      delete "/api/v3/roles/#{role.id}", headers: @headers
    end
  end

  # authentication

  test "authentication returns 401 without a token" do
    get "/api/v3/roles"
    assert_response :unauthorized
  end

  test "authentication returns 401 with an expired token" do
    expired_token = JsonWebToken.encode({user_id: @user.id}, 1.hour.ago.to_i)
    get "/api/v3/roles", headers: {"Authorization" => "Bearer #{expired_token}"}
    assert_response :unauthorized
  end
end
