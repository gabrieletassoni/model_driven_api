require "test_helper"

# A secret column a model already hides (Devise's encrypted_password, a column in its own
# json_attrs[:except], write_only_attributes) is never readable through the API: not in v3
# attributes, not through v2 request options, not through Ransack filters or sorts (private ticket 6313).
class ApiHiddenSecretsTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user)
  end

  def body = JSON.parse(response.body)

  test "MDA-123 v3 never returns encrypted_password" do
    get "/api/v3/users/#{@user.id}", headers: @headers

    assert_response :ok
    assert body.dig("data", "attributes").key?("email")
    refute body.dig("data", "attributes").key?("encrypted_password")
  end

  # Ransack

  test "MDA-119 Ransack v2 q[] cannot filter by encrypted_password" do
    other = create_user
    get "/api/v2/users", params: {a: {only: %w[id]}, q: {encrypted_password_start: other.encrypted_password}},
      headers: @headers

    assert_equal [@user.id, other.id].sort, body.map { |u| u["id"] }.sort
  end

  test "MDA-119 Ransack v2 q[s] cannot sort by encrypted_password" do
    other = create_user
    @user.update_column(:encrypted_password, "$2a$12$zzzz")
    other.update_column(:encrypted_password, "$2a$12$aaaa")
    ids = ->(sort) { get("/api/v2/users", params: {a: {only: %w[id]}, q: {s: sort}}, headers: @headers) && body.map { |u| u["id"] } }

    assert_equal ids.call("encrypted_password desc"), ids.call("encrypted_password asc")
  end

  test "MDA-119 Ransack v3 filter cannot match encrypted_password" do
    other = create_user
    get "/api/v3/users", params: {filter: {encrypted_password: other.encrypted_password}}, headers: @headers

    assert_equal [@user.id, other.id].sort, body["data"].map { |u| u["id"].to_i }.sort
  end

  test "MDA-119 Ransack v3 sort cannot order by encrypted_password" do
    other = create_user
    @user.update_column(:encrypted_password, "$2a$12$zzzz")
    other.update_column(:encrypted_password, "$2a$12$aaaa")

    get "/api/v3/users", headers: @headers
    unsorted = body["data"].map { |u| u["id"] }
    get "/api/v3/users", params: {sort: "-encrypted_password"}, headers: @headers
    descending = body["data"].map { |u| u["id"] }
    get "/api/v3/users", params: {sort: "encrypted_password"}, headers: @headers

    assert_equal [unsorted, unsorted], [descending, body["data"].map { |u| u["id"] }]
  end

  test "MDA-119 Ransack keeps every other column filterable" do
    other = create_user
    get "/api/v2/users", params: {a: {only: %w[id]}, q: {email_eq: other.email}}, headers: @headers

    assert_equal [other.id], body.map { |u| u["id"] }
  end
end
