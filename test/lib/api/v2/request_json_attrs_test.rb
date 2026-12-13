require "test_helper"

# How a record serializes the options a client sent (a / json_attrs), rule by rule
# (private ticket 6285). Methods defined in this file count as "our code": it lives in this gem,
# which depends on thecore_backend_commons.
class Api::V2::RequestJsonAttrsTest < ActiveSupport::TestCase
  include G3Helpers

  def serialize(record, options) = record.as_json(Api::V2::RequestJsonAttrs.from_params(options))

  def role = @role ||= create_role(name: "Reader")

  # Subclassing a model runs thecore's default-module registry, which rewrites the json_attrs
  # class variable the subclass shares with its parent: put the parents' back.
  setup do
    ModelDrivenApi::Current.reset
    @saved_json_attrs = [Role, User, PushMessage].to_h { |model| [model, model.json_attrs] }
  end

  teardown do
    @saved_json_attrs.each { |model, attrs| model.json_attrs = attrs }
  end

  # attributes the model hides by default

  # Hides columns the way Devise does, by adding them to :except: a secret (encrypted_password)
  # and sign-in tracking (last_sign_in_at), which frontends may read through a[only].
  def devise_like
    @devise_like ||= Class.new(User) do
      def self.name = "DeviseLikeUser"

      def serializable_hash(options = nil)
        options = (options || {}).dup
        options[:except] = Array(options[:except]) + %w[encrypted_password last_sign_in_at]
        super
      end
    end
  end

  def devise_user = @devise_user ||= devise_like.find(create_user.id)

  test "MDA-109 attributes the model hides by default are never served through only when they are secrets" do
    assert_equal({"id" => devise_user.id}, serialize(devise_user, only: %w[id encrypted_password]))
  end

  test "MDA-109 attributes the model hides by default are still served through only when their name is not a secret's" do
    assert_equal({"id" => devise_user.id, "last_sign_in_at" => nil}, serialize(devise_user, only: %w[id last_sign_in_at]))
  end

  test "MDA-109 attributes the model hides by default are never served as methods" do
    assert_equal({"id" => devise_user.id}, serialize(devise_user, only: %w[id], methods: %w[encrypted_password]))
  end

  test "MDA-109 attributes the model hides by default stay hidden when the client only excludes other columns" do
    refute serialize(devise_user, except: %w[email]).key?("encrypted_password")
  end

  # methods

  def methods_klass
    @methods_klass ||= Class.new(Role) do
      def self.name = "Role"
      def self.json_attrs = {methods: %i[declared_writer!]}

      def declared_writer!
        update_column(:name, "written on purpose")
        "declared"
      end

      def our_reader = "read #{name}"

      def our_writer
        update_column(:name, "written by accident")
        "written"
      end

      def our_bang! = "bang"

      def our_with_argument(value) = value

      def our_raising = raise(ArgumentError, "boom")

      private

      def our_private = "private"
    end.tap do |klass|
      # A fake location on purpose: the method must look written in a foreign gem.
      klass.module_eval("def foreign_reader = 'foreign'", "/opt/elsewhere/gems/foreign-1.0/lib/foreign.rb", 1) # standard:disable Style/EvalWithLocation
    end
  end

  def record = @record ||= methods_klass.find(role.id)

  test "MDA-110 methods run as before when the model declares them, side effects included" do
    assert_equal({"id" => role.id, "declared_writer!" => "declared"}, serialize(record, only: %w[id], methods: %w[declared_writer!]))
    assert_equal "written on purpose", role.reload.name
  end

  test "MDA-110 methods serve an undeclared public reader written in our code" do
    assert_equal({"id" => role.id, "our_reader" => "read Reader"}, serialize(record, only: %w[id], methods: %w[our_reader]))
  end

  test "MDA-110 methods drop an undeclared method of ours that writes, keeping the other fields and the data" do
    assert_equal({"id" => role.id, "our_reader" => "read Reader"}, serialize(record, only: %w[id], methods: %w[our_writer our_reader]))
    assert_equal "Reader", role.reload.name
  end

  test "MDA-110 methods drop an undeclared method that raises, instead of failing the response" do
    assert_equal({"id" => role.id}, serialize(record, only: %w[id], methods: %w[our_raising]))
  end

  test "MDA-110 methods never call undeclared names ending in ! or =, private ones, or ones needing arguments" do
    assert_equal({"id" => role.id}, serialize(record, only: %w[id], methods: %w[our_bang! name= our_private our_with_argument]))
  end

  test "MDA-110 methods never call methods written outside the app and the thecore gems" do
    assert_equal({"id" => role.id}, serialize(record, only: %w[id], methods: %w[foreign_reader]))
  end

  test "MDA-110 methods never call methods of a non-thecore gem installed inside the app, as deploy images do (/app/vendor/bundle)" do
    gem_dir = Rails.root.join("vendor/bundle/ruby/3.3.0/gems/foreign-1.0").to_s
    foreign = Gem::Specification.new { |spec|
      spec.name = "foreign"
      spec.version = "1.0"
    }
    foreign.define_singleton_method(:full_gem_path) { gem_dir }
    Gem.stub(:loaded_specs, Gem.loaded_specs.merge("foreign" => foreign)) do
      methods_klass.module_eval("def bundled_reader = 'bundled'", File.join(gem_dir, "lib/foreign.rb"), 1) # standard:disable Style/EvalWithLocation

      assert_equal({"id" => role.id}, serialize(record, only: %w[id], methods: %w[bundled_reader]))
    end
  end

  test "MDA-110 methods never call framework methods" do
    assert_equal({"id" => role.id}, serialize(record, only: %w[id], methods: %w[destroy touch attributes delete]))
    assert_equal true, Role.exists?(role.id)
  end

  test "MDA-110 methods serve columns, associations and <association>_ids as plain reads" do
    user = create_user
    user.roles << role

    assert_equal({"id" => user.id, "email" => user.email, "role_ids" => [role.id]}, serialize(user, only: %w[id], methods: %w[email role_ids]))
  end

  # methods / callbacks
  # Callbacks written by us and left public (private ticket 6314). Their side effects may live
  # outside the database (Redis, mail, HTTP), where the read-only guard can't see them.

  def calls = @calls ||= []

  def callback_klass
    @callback_klass ||= begin
      log = calls
      Class.new(Role) do
        def self.name = "Role"
        def self.json_attrs = {methods: %i[declared_callback]}

        before_validation :our_validation_callback
        after_save :our_external_callback
        after_commit :declared_callback

        define_method(:our_validation_callback) {
          log << :validation
          "validation"
        }
        define_method(:our_external_callback) {
          log << :external
          "external"
        }
        define_method(:declared_callback) { "declared" }

        def our_reader = "read #{name}"
      end
    end
  end

  def callback_record = @callback_record ||= callback_klass.find(role.id)

  def callback_user_class
    log = calls
    Class.new(User) do
      after_save :our_external_callback
      define_method(:our_external_callback) { log << :external }
    end
  end

  test "MDA-115 methods callbacks never call an undeclared callback, whichever chain registers it" do
    assert_equal({"id" => role.id}, serialize(callback_record, only: %w[id], methods: %w[our_validation_callback our_external_callback]))
    assert_empty calls
  end

  test "MDA-115 methods callbacks still run a callback the model declares in json_attrs[:methods]" do
    assert_equal({"id" => role.id, "declared_callback" => "declared"}, serialize(callback_record, only: %w[id], methods: %w[declared_callback]))
  end

  test "MDA-115 methods callbacks still serve a public method of ours that is not a callback" do
    assert_equal({"id" => role.id, "our_reader" => "read Reader"}, serialize(callback_record, only: %w[id], methods: %w[our_reader]))
  end

  test "MDA-115 methods callbacks log the refusal as a callback" do
    warns = capture_warns do
      serialize(callback_record, only: %w[id], methods: %w[our_external_callback])
    end

    assert_equal 1, warns.grep(/Role#our_external_callback dropped \(a callback\)/).size
  end

  test "MDA-115 methods callbacks apply to included records too" do
    with_const(Object, :CallbackUser, callback_user_class) do
      message_class = Class.new(PushMessage) do
        def self.name = "PushMessage"
        belongs_to :callback_sender, class_name: "CallbackUser", foreign_key: :sender_user_id, optional: true
      end
      user = create_user
      message = create_push_message(sender: user)

      assert_equal({"id" => message.id, "callback_sender" => {"id" => user.id}},
        serialize(message_class.find(message.id), only: %w[id],
          include: {callback_sender: {only: %w[id], methods: %w[our_external_callback]}}))
      assert_empty calls
    end
  end

  test "MDA-115 methods callbacks apply to a polymorphic record with the rules of its own class" do
    with_const(Object, :CallbackUser, callback_user_class) do
      message_class = Class.new(PushMessage) do
        def self.name = "PushMessage"
        belongs_to :subject, polymorphic: true, foreign_key: :sender_user_id, foreign_type: :message_type, optional: true
      end
      user = create_user
      message = create_push_message(sender: user)
      message.update_column(:message_type, "CallbackUser")

      assert_equal({"id" => message.id, "subject" => {"id" => user.id}},
        serialize(message_class.find(message.id), only: %w[id],
          include: {subject: {only: %w[id], methods: %w[our_external_callback]}}))
      assert_empty calls
    end
  end

  test "MDA-111 methods log each dropped name once per request" do
    warns = capture_warns do
      serialize([record, record], only: %w[id], methods: %w[destroy])
    end

    assert_equal 1, warns.grep(/Role#destroy dropped \(not written in the app or a thecore gem\)/).size
  end

  # include

  def user_with_role = @user_with_role ||= create_user.tap { |u| u.roles << role }

  test "MDA-112 include keeps real associations and applies the rules to the associated records" do
    assert_equal({"id" => user_with_role.id, "roles" => [{"name" => "Reader"}]},
      serialize(user_with_role, only: %w[id], include: {roles: {only: %w[name], methods: %w[destroy]}}))
    assert_equal true, Role.exists?(role.id)
  end

  test "MDA-112 include accepts the array form" do
    assert_equal %w[id roles], serialize(user_with_role, only: %w[id], include: %w[roles destroy]).keys
  end

  test "MDA-112 include follows a polymorphic association with the rules of each record's own class" do
    user = user_with_role
    # The dummy app's only polymorphic association is Active Storage's, which it doesn't
    # configure: a test-only one over PushMessage's existing sender_user_id / message_type.
    klass = Class.new(PushMessage) do
      def self.name = "PushMessage"
      belongs_to :subject, polymorphic: true, foreign_key: :sender_user_id, foreign_type: :message_type, optional: true
    end
    message = create_push_message(sender: user)
    message.update_column(:message_type, "User")

    assert_equal({"id" => message.id, "subject" => {"email" => user.email}},
      serialize(klass.find(message.id), only: %w[id], include: {subject: {only: %w[email], methods: %w[destroy]}}))
    assert_equal true, User.exists?(user.id)
    assert_equal({"id" => message.id, "subject" => {"id" => user.id, "roles" => [{"name" => "Reader"}]}},
      serialize(klass.find(message.id), only: %w[id], include: {subject: {only: %w[id], include: {roles: {only: %w[name]}}}}))
  end

  test "MDA-113 applies the same rules to ActiveModel objects a custom action returns" do
    summary_class = Class.new do
      include ActiveModel::Serializers::JSON

      def self.name = "Summary"
      def attributes = {"title" => nil}
      def title = "Summary"
      def wipe_roles = Role.delete_all
      def total = Role.count
    end
    role

    assert_equal({"title" => "Summary", "total" => 1}, serialize(summary_class.new, methods: %w[wipe_roles total instance_variables]))
    assert_equal true, Role.exists?(role.id)
  end

  test "MDA-114 leaves options built by the code untouched" do
    assert role.as_json(only: %w[id], methods: %w[destroy]).key?("destroy")
  end
end
