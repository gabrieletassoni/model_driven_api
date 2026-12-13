require "test_helper"

class ApiExceptionManagementTest < ActiveSupport::TestCase
  # Includes the concern into a fresh controller class while Rails.env.production? is true.
  def production_controller_class
    Rails.env.stub(:production?, true) do
      Class.new(ActionController::API) { include ApiExceptionManagement }
    end
  end

  # rescue_from registration only happens when Rails.env.production? is truthy AT THE MOMENT
  # the concern is included (see the gem's docs/agents/invariants-and-gotchas.md: "ApiExceptionManagement rescue_from
  # handlers are production-only"). Api::V2/V3::ApplicationController already loaded in this
  # test process with production? false, so we verify the registration in isolation instead,
  # by including the concern into a fresh class with Rails.env stubbed production first.
  test "MDA-127 rescue_from registration (Rails.env.production?): registers ActiveRecord::RecordNotDestroyed alongside RecordInvalid, both handled by invalid!" do
    klass = production_controller_class
    registrations = klass.rescue_handlers.select { |name, _| name.start_with?("ActiveRecord::Record") }.to_h

    assert_equal :invalid!, registrations["ActiveRecord::RecordNotDestroyed"]
    assert_equal :invalid!, registrations["ActiveRecord::RecordInvalid"]
  end

  # Registration alone proves nothing about dispatch: Rails tries rescue_from handlers from
  # the LAST declared to the first, so a catch-all StandardError declared after the specific
  # handlers used to shadow all of them — in production every AccessDenied, RecordNotFound,
  # RecordInvalid... answered 500 (e.g. POST /authenticate with wrong credentials). This
  # asserts which handler Rails actually selects for each exception.

  def controller = @controller ||= production_controller_class.new

  def selected_handler(exception)
    controller.handler_for_rescue(exception)&.name
  end

  def record = @record ||= Role.new

  {
    "AuthenticateUser::AccessDenied" => [-> { AuthenticateUser::AccessDenied.new }, :unauthenticated!],
    "CanCan::AccessDenied" => [-> { CanCan::AccessDenied.new }, :unauthorized!],
    "ActiveRecord::RecordNotFound" => [-> { ActiveRecord::RecordNotFound.new }, :not_found!],
    "ActiveRecord::StaleObjectError" => [-> { ActiveRecord::StaleObjectError.new }, :stale!]
  }.each do |name, (build, expected)|
    test "MDA-127 rescue_from dispatch precedence (Rails.env.production?): routes #{name} to #{expected}, not the StandardError catch-all" do
      assert_equal expected, selected_handler(build.call)
    end
  end

  test "MDA-127 rescue_from dispatch precedence (Rails.env.production?): routes RecordInvalid and RecordNotDestroyed to invalid!" do
    assert_equal :invalid!, selected_handler(ActiveRecord::RecordInvalid.new(record))
    assert_equal :invalid!, selected_handler(ActiveRecord::RecordNotDestroyed.new("blocked", record))
  end

  # Unreachable while the catch-all shadowed it; it used to point straight at api_error,
  # which takes keywords only, so the handler itself raised ArgumentError when reached.
  # It was routed to invalid!, which reads exception.record: RecordNotUnique has none, so
  # the handler itself raised NoMethodError and every unique-index violation answered 500.
  test "MDA-127 rescue_from dispatch precedence (Rails.env.production?): handles RecordNotUnique with 422, without leaking the database error" do
    exception = ActiveRecord::RecordNotUnique.new(
      'PG::UniqueViolation: ERROR:  duplicate key value violates unique constraint "index_roles_on_name"'
    )
    assert_equal :not_unique!, selected_handler(exception)

    rendered = nil
    controller.define_singleton_method(:render) { |**opts| rendered = opts }
    controller.handler_for_rescue(exception).call(exception)

    assert_equal 422, rendered[:status]
    assert_predicate rendered[:json][:error], :present?
    refute_includes rendered[:json][:error], "PG::"
    refute_includes rendered[:json][:error], "index_roles_on_name"
  end

  test "MDA-127 rescue_from dispatch precedence (Rails.env.production?): handles EndpointValidationError without the handler itself crashing" do
    exception = EndpointValidationError.new("verb not allowed")
    assert_equal :endpoint_invalid!, selected_handler(exception)

    rendered = nil
    controller.define_singleton_method(:render) { |**opts| rendered = opts }
    controller.handler_for_rescue(exception).call(exception)

    assert_equal 501, rendered[:status]
    assert_equal "verb not allowed", rendered[:json][:error]
  end

  # A NoMethodError is a code bug, not a missing resource: answering 404 would disguise it
  # as "not found". It was mapped to not_found!, but that mapping was dead code while the
  # catch-all shadowed it (so production always answered 500); keep 500.
  test "MDA-127 rescue_from dispatch precedence (Rails.env.production?): routes NoMethodError to fivehundred! (a code bug is not a missing resource)" do
    assert_equal :fivehundred!, selected_handler(NoMethodError.new("undefined method"))
  end

  test "MDA-127 rescue_from dispatch precedence (Rails.env.production?): still routes any other StandardError to fivehundred!" do
    assert_equal :fivehundred!, selected_handler(RuntimeError.new("boom"))
  end

  # invalid! itself is defined unconditionally (only the rescue_from line above is
  # production-gated), so its behaviour can be exercised directly in any environment.

  def handler
    @handler ||= Class.new do
      include ApiExceptionManagement
      attr_reader :rendered

      def render(**opts)
        @rendered = opts
      end

      def head(status)
        @rendered = {status: status}
      end
    end.new
  end

  def invalid_record
    @invalid_record ||= Role.new.tap { |role| role.errors.add(:base, "cannot delete: has dependent records") }
  end

  test "MDA-127 #invalid! (the handler shared by RecordInvalid and RecordNotDestroyed) responds 422 with the record's error messages for a RecordNotDestroyed exception" do
    exception = ActiveRecord::RecordNotDestroyed.new("blocked", invalid_record)

    handler.send(:invalid!, exception)

    assert_equal 422, handler.rendered[:status]
    assert_includes handler.rendered[:json][:error], "cannot delete: has dependent records"
  end

  test "MDA-127 #invalid! (the handler shared by RecordInvalid and RecordNotDestroyed) responds 422 with the record's error messages for a RecordInvalid exception (existing behaviour, unchanged)" do
    exception = ActiveRecord::RecordInvalid.new(invalid_record)

    handler.send(:invalid!, exception)

    assert_equal 422, handler.rendered[:status]
    assert_includes handler.rendered[:json][:error], "cannot delete: has dependent records"
  end
end
