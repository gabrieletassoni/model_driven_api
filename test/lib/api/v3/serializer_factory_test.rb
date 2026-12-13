require "test_helper"

class Api::V3::SerializerFactoryTest < ActiveSupport::TestCase
  include G3Helpers

  # .serializer_for

  def serializer_class = Api::V3::SerializerFactory.serializer_for(Role)

  test "MDA-121 .serializer_for returns a class" do
    assert_kind_of Class, serializer_class
  end

  test "MDA-121 .serializer_for assigns a named constant Api::V3::RoleSerializer" do
    Api::V3::SerializerFactory.serializer_for(Role)
    assert_equal "constant", defined?(Api::V3::RoleSerializer)
  end

  test "MDA-121 .serializer_for returns the same class on repeated calls (memoized)" do
    first = Api::V3::SerializerFactory.serializer_for(Role)
    second = Api::V3::SerializerFactory.serializer_for(Role)
    assert_same first, second
  end

  test "MDA-121 .serializer_for generates a class that includes JSONAPI::Serializer" do
    assert_includes serializer_class.ancestors, JSONAPI::Serializer
  end

  test "MDA-121 .serializer_for serializes a record into a JSON:API data envelope" do
    role = Role.new(id: 1, name: "Admin")
    result = serializer_class.new(role).serializable_hash
    assert_equal :roles, result[:data][:type]
    assert_equal "Admin", result[:data][:attributes][:name]
  end

  test "MDA-121 .serializer_for derives attributes from json_attrs except: when only: is absent" do
    role = Role.new(id: 1, name: "Admin")
    result = serializer_class.new(role).serializable_hash
    attrs = result[:data][:attributes].keys.map(&:to_s)
    assert_includes attrs, "name"
    %w[lock_version created_at updated_at id].each { |attr| refute_includes attrs, attr }
  end

  # .serializer_for with include: in json_attrs

  test "MDA-121 .serializer_for with include: in json_attrs declares a has_many :users relationship on the serializer" do
    # ModelDrivenApiRole sets include: [users: { only: [:id] }]
    assert serializer_class.relationships_to_serialize.key?(:users)
  end

  test "MDA-121 .serializer_for with include: in json_attrs caches the nested serializer as UserForRoleSerializer" do
    Api::V3::SerializerFactory.serializer_for(Role)
    assert_equal "constant", defined?(Api::V3::UserForRoleSerializer)
  end

  test "MDA-121 .serializer_for with include: in json_attrs includes relationship linkage in the serialized output" do
    role = Role.create!(name: "Admin")
    user = User.create!(email: "rel@example.com", encrypted_password: BCrypt::Password.create("x"))
    role.users << user

    result = serializer_class.new(role, include: [:users]).serializable_hash
    assert result[:data][:relationships].key?(:users)
    user_ids = result[:data][:relationships][:users][:data].map { |d| d[:id] }
    assert_includes user_ids, user.id.to_s
  end

  test "MDA-121 .serializer_for with include: in json_attrs sideloads users in the included array when include: [:users] is passed" do
    role = Role.create!(name: "Admin")
    user = User.create!(email: "side@example.com", encrypted_password: BCrypt::Password.create("x"))
    role.users << user

    result = serializer_class.new(role, include: [:users]).serializable_hash
    assert_kind_of Array, result[:included]
    assert_equal :users, result[:included].first[:type]
  end

  test "MDA-121 .serializer_for with include: in json_attrs sideloaded users have only the attributes from the nested spec (only: [:id])" do
    role = Role.create!(name: "Admin")
    user = User.create!(email: "spec@example.com", encrypted_password: BCrypt::Password.create("x"))
    role.users << user

    result = serializer_class.new(role, include: [:users]).serializable_hash
    included_user = result[:included].first
    # only: [:id] → id is the JSON:API id field; attributes key is absent or empty
    assert_empty included_user[:attributes].to_h
  end

  test "MDA-121 .serializer_for with methods: in json_attrs generates a block-form attribute for each method" do
    stub_model = Class.new do
      def self.json_attrs = {methods: [:greeting]}
      def self.column_names = ["id"]
      def self.reflect_on_all_associations = []
      def self.model_name = ActiveModel::Name.new(self, nil, "stub_model")
      include ActiveModel::Model
      attr_accessor :id
      def greeting = "hello"
    end
    with_const(Object, :StubModel, stub_model) do
      serializer = Api::V3::SerializerFactory.serializer_for(StubModel)
      instance = StubModel.new(id: 1)
      result = serializer.new(instance).serializable_hash
      assert_equal "hello", result[:data][:attributes][:greeting]
    end
  end

  test "MDA-121 .serializer_for when a host app defines Api::V3::RoleSerializer explicitly returns the explicit class without overriding it" do
    explicit = Class.new do
      include JSONAPI::Serializer
      attributes :name
    end
    with_const(Api::V3, :RoleSerializer, explicit) do
      result = Api::V3::SerializerFactory.serializer_for(Role)
      assert_equal Api::V3::RoleSerializer, result
    end
  end

  # .extract_includes

  test "MDA-122 .extract_includes returns empty hash for nil" do
    assert_equal({}, Api::V3::SerializerFactory.extract_includes(nil))
  end

  test "MDA-122 .extract_includes maps symbol items to key => nil" do
    assert_equal({roles: nil}, Api::V3::SerializerFactory.extract_includes([:roles]))
  end

  test "MDA-122 .extract_includes maps hash items to key => spec" do
    spec = {only: [:id]}
    assert_equal({users: spec}, Api::V3::SerializerFactory.extract_includes([users: spec]))
  end

  test "MDA-122 .extract_includes handles mixed symbol and hash items" do
    result = Api::V3::SerializerFactory.extract_includes([:roles, {users: {only: [:id]}}])
    assert_equal({roles: nil, users: {only: [:id]}}, result)
  end
end
