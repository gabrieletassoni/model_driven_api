require "test_helper"

class Api::V2::RolesDestroyTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user)
    @role = create_role
  end

  # Every Role instance's destroy fails with a validation error for the duration of the block
  # (Role inherits destroy from ActiveRecord, so the override is simply removed afterwards).
  def with_destroy_blocked
    Role.define_method(:destroy) do
      errors.add(:base, "cannot delete: has dependent records")
      false
    end
    yield
  ensure
    Role.send(:remove_method, :destroy)
  end

  # DELETE /api/v2/roles/:id when destroy is blocked

  test "DELETE /api/v2/roles/:id when destroy is blocked returns HTTP 422 instead of a bare 500" do
    with_destroy_blocked { delete "/api/v2/roles/#{@role.id}", headers: @headers }
    assert_response :unprocessable_entity
  end

  test "DELETE /api/v2/roles/:id when destroy is blocked includes the validation error message in the response body" do
    with_destroy_blocked { delete "/api/v2/roles/#{@role.id}", headers: @headers }
    json = JSON.parse(response.body)
    assert_includes json["error"], "cannot delete: has dependent records"
  end

  test "DELETE /api/v2/roles/:id when destroy is blocked does not destroy the record" do
    with_destroy_blocked do
      assert_no_difference("Role.count") { delete "/api/v2/roles/#{@role.id}", headers: @headers }
    end
  end

  # DELETE /api/v2/roles/:id when destroy succeeds

  test "DELETE /api/v2/roles/:id when destroy succeeds returns HTTP 200" do
    delete "/api/v2/roles/#{@role.id}", headers: @headers
    assert_response :ok
  end

  test "DELETE /api/v2/roles/:id when destroy succeeds destroys the record" do
    assert_difference("Role.count", -1) { delete "/api/v2/roles/#{@role.id}", headers: @headers }
  end
end
