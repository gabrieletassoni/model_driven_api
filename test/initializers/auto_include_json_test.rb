require "test_helper"

class AutoIncludeJsonTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(email: "test@example.com", encrypted_password: BCrypt::Password.create("password"))
    @role1 = Role.create!(name: "Admin")
    @role2 = Role.create!(name: "Manager")
    @user.roles << @role1
    @user.roles << @role2
  end

  def json_attrs
    {
      except: [:lock_version, :updated_at, :encrypted_password],
      include: {roles: {only: [:id, :name]}}
    }
  end

  test "MDA-124 User#to_json with includes returns valid JSON with associations included" do
    json = User.where(id: @user.id).first.to_json(json_attrs)
    parsed = JSON.parse(json)
    assert parsed.key?("roles")
    assert_equal 2, parsed["roles"].size
    assert_equal %w[Admin Manager], parsed["roles"].map { |r| r["name"] }.sort
  end

  # Rails 8.1's JSON encoder hands as_json a frozen options hash; json_attrs is shared per model.
  test "MDA-124 User#as_json with frozen options serializes the includes and leaves the caller's options untouched" do
    options = json_attrs.deep_dup.freeze
    parsed = @user.reload.as_json(options)
    assert_equal %w[Admin Manager], parsed["roles"].map { |r| r["name"] }.sort
    assert_equal json_attrs, options
  end

  test "MDA-124 User#as_json with frozen options does the same through to_json" do
    options = json_attrs.deep_dup.freeze
    parsed = JSON.parse(@user.reload.to_json(options))
    assert_equal %w[Admin Manager], parsed["roles"].map { |r| r["name"] }.sort
    assert_equal json_attrs, options
  end

  test "MDA-124 User.all.to_json with includes eager loads associations and serializes cleanly" do
    json = User.all.to_json(json_attrs)
    parsed = JSON.parse(json)
    user_json = parsed.find { |u| u["id"] == @user.id }
    assert user_json.key?("roles")
    assert_equal 2, user_json["roles"].size
  end
end
