require "test_helper"

# Covers the default `json_attrs` module registered into
# ThecoreBackendCommons::DefaultModuleRegistry (ADR 0001, issue #5) --
# distinct from test/initializers/auto_include_json_test.rb, which covers the
# unrelated AutoIncludeJson `to_json(include:)` cascading monkeypatch.
class DefaultJsonAttrsTest < ActiveSupport::TestCase
  # a dummy-app model with no explicit Api::ModelName concern

  test "MDA-105 a dummy-app model with no explicit Api::ModelName concern gets the generic default module included" do
    assert_equal true, RoleUser.include?(ModelDrivenApiDefaultJsonAttrs)
  end

  # The default is `except: []` (all columns, no associations). thecore_backend_commons >= 3.14
  # includes BaseApplicationRecordConcern after it, which merges its own methods in.
  test "MDA-105 a dummy-app model with no explicit Api::ModelName concern responds to .json_attrs with the sensible default (all columns, no associations)" do
    assert_equal [], RoleUser.json_attrs[:except]
    assert_empty RoleUser.json_attrs.keys - %i[except methods]
    Array(RoleUser.json_attrs[:methods]).each do |m|
      assert RoleUser.new.respond_to?(m, true), "RoleUser does not respond to #{m}"
    end
  end

  test "MDA-105 a dummy-app model with no explicit Api::ModelName concern lands json_attrs as an *own* method, satisfying the info_controller's instance_methods(false) check" do
    assert_includes RoleUser.instance_methods(false), :json_attrs
  end

  # a dummy-app model with an explicit concern (Role, via ModelDrivenApiRole)

  test "MDA-105 a dummy-app model with an explicit concern (Role, via ModelDrivenApiRole) keeps its customized json_attrs -- the default does not clobber or survive underneath it" do
    assert_equal %i[created_at lock_version updated_at], Role.json_attrs[:except].sort
    assert_equal [users: {only: [:id]}], Role.json_attrs[:include]
    refute_equal({except: []}, Role.json_attrs)
  end

  test "MDA-105 a dummy-app model with an explicit concern (Role, via ModelDrivenApiRole) still lands json_attrs as an own method" do
    assert_includes Role.instance_methods(false), :json_attrs
  end

  # abstract/STI exclusion

  test "MDA-105 abstract/STI exclusion: ApplicationRecord itself never receives the default (abstract_class)" do
    assert_equal true, ApplicationRecord.abstract_class?
    assert_equal false, ApplicationRecord.include?(ModelDrivenApiDefaultJsonAttrs)
  end
end

class DefaultJsonAttrsInfoEndpointsTest < ActionDispatch::IntegrationTest
  # GET /api/v2/info/schema and /api/v2/info/dsl

  setup do
    @user = create_user
    @role = create_role
    @headers = auth_headers_for(@user)
    # Ensure RoleUser (the no-explicit-concern fixture above) is actually
    # loaded/autoloaded and has at least one row before hitting either
    # endpoint -- ApplicationRecord.subclasses only reflects classes that
    # have already been referenced, and these actions walk that list.
    RoleUser.create!(role: @role, user: @user)
  end

  test "MDA-102 /schema includes the default-only model, with its columns introspected" do
    get "/api/v2/info/schema", headers: @headers
    assert_response :ok

    json = JSON.parse(response.body)
    assert json.key?("role_users")
    assert json["role_users"].key?("created_at")
    assert_equal %w[role user], json["role_users"]["associations"]["belongs_to"].sort
    assert json["role_users"].key?("methods")
    assert_equal Array(RoleUser.json_attrs[:methods]).map(&:to_s).presence, json["role_users"]["methods"]
  end

  test "MDA-103 /dsl exposes the resolved default json_attrs for the default-only model -- not nil" do
    get "/api/v2/info/dsl", headers: @headers
    assert_response :ok

    json = JSON.parse(response.body)
    assert json.key?("role_users")
    assert_equal RoleUser.json_attrs.as_json, json["role_users"]
    assert_equal [], json["role_users"]["except"]
  end

  test "MDA-103 /dsl still exposes Role's customized json_attrs unaffected by the default" do
    get "/api/v2/info/dsl", headers: @headers
    json = JSON.parse(response.body)

    refute_nil json["roles"]
    assert_equal %w[created_at lock_version updated_at], json["roles"]["except"].sort
    assert_equal [{"users" => {"only" => ["id"]}}], json["roles"]["include"]
  end
end
