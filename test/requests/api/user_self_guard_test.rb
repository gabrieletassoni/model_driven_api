# frozen_string_literal: true

require 'test_helper'

# A User's own record is guarded however the path reaches it (docs/BEHAVIOUR_INVENTORY.md, MDA-168).
class UserSelfGuardTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user).except('Accept')
    @paths = ["users/#{@user.id}", "user/#{@user.id}", "users/0#{@user.id}", "User/#{@user.id}"]
  end

  def body(version, attributes)
    (version == 'v3' ? { data: { attributes: attributes } } : { user: attributes }).to_json
  end

  test 'MDA-168 nobody makes themselves admin, whatever the spelling of the path' do
    %w[v2 v3].each do |version|
      @paths.each do |path|
        patch "/api/#{version}/#{path}", params: body(version, admin: true), headers: @headers

        assert_response :forbidden, "#{version} #{path}"
      end
      put "/api/#{version}/roles/#{@user.id}?ctrl=users", params: body(version, admin: true), headers: @headers
    end
    assert_not @user.reload.admin
  end

  test 'MDA-168 nor through a multi update, alone or among others' do
    other = create_user
    ["ids=#{@user.id}", "ids=#{other.id},0#{@user.id}", "ids[]=#{other.id}&ids[]=#{@user.id}"].each do |ids|
      patch "/api/v2/users/0/multi?#{ids}", params: body('v2', admin: true), headers: @headers
      assert_response :forbidden, ids
    end
    assert_not @user.reload.admin
    assert_not other.reload.admin
  end

  test 'MDA-168 nobody deletes themselves, by any of those paths' do
    (@paths.map { |path| "v2/#{path}" } + @paths.map { |path| "v3/#{path}" } +
      ["v2/users/0/multi?ids=#{@user.id}"]).each do |path|
      delete "/api/#{path}", headers: @headers
      assert_response :forbidden, path
    end
    assert User.exists?(@user.id)
  end

  test "MDA-168 other Users' records, and the harmless attributes of one's own, stay with the abilities" do
    other = create_user
    patch "/api/v2/user/#{other.id}", params: body('v2', locked: true), headers: @headers
    assert_response :ok
    patch "/api/v2/users/0/multi?ids=#{other.id}", params: body('v2', locked: false), headers: @headers
    assert_response :ok
    patch "/api/v2/users/#{@user.id}", params: body('v2', email: 'new@example.com'), headers: @headers
    assert_response :ok
  end

  test 'MDA-168 nor with another spelling of the attributes' do
    foreign = RoleUser.create!(user: create_user, role: create_role)
    hash = @user.encrypted_password
    [{ 'admin(1i)' => '1' }, { 'locked(1i)' => '1' }, { attributes: { admin: true } },
     { attributes: { encrypted_password: 'x' } }, { role_user_ids: [foreign.id] }].each do |attributes|
      %w[v2/users v3/users].each do |path|
        patch "/api/#{path}/#{@user.id}", params: body(path[0, 2], attributes), headers: @headers
        assert_response :forbidden, "#{path} #{attributes}"
      end
      patch "/api/v2/users/0/multi?ids=#{@user.id}", params: body('v2', attributes), headers: @headers
      assert_response :forbidden, "multi #{attributes}"
    end
    [[['admin', true]], [['encrypted_password', 'x']], 'admin'].each do |attributes|
      patch "/api/v3/users/#{@user.id}", params: body('v3', attributes), headers: @headers
    end

    @user.reload
    assert_equal [false, false, hash], [@user.admin, @user.locked, @user.encrypted_password]
    assert_empty @user.roles
  end
end
