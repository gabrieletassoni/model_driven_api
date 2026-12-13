# frozen_string_literal: true

require 'test_helper'

# Error answers (docs/BEHAVIOUR_INVENTORY.md, MDA-126..MDA-129, #25): the ApiExceptionManagement map
# answers in every environment but development, a 500 never carries the exception's message.
class ErrorAnswersTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user).merge('Content-Type' => 'application/json', 'Accept' => 'application/json')
  end

  test 'MDA-126 handlers answer in the test environment: a missing record is a 404, not an exception' do
    get '/api/v2/roles/999999', headers: @headers

    assert_response :not_found
    assert_equal({ 'error' => "Couldn't find Role with 'id'=\"999999\"" }, response.parsed_body)
  end

  test "MDA-126 in development no handler is registered (Rails' error page)" do
    klass = Rails.env.stub(:development?, true) { Class.new(ActionController::API) { include ApiExceptionManagement } }

    assert_empty klass.rescue_handlers
  end

  test 'MDA-126 in production the StandardError catch-all is declared first, so the specific handlers win' do
    klass = Rails.env.stub(:production?, true) { Class.new(ActionController::API) { include ApiExceptionManagement } }

    assert_equal 'StandardError', klass.rescue_handlers.first.first
    assert_equal :not_found!, klass.new.handler_for_rescue(ActiveRecord::RecordNotFound.new)&.name
  end

  test "MDA-127 CanCan::AccessDenied answers 403 with CanCan's message" do
    Ability.stub(:new, ->(*) { Object.new.extend(CanCan::Ability) }) do
      get '/api/v2/roles', headers: @headers
    end

    assert_response :forbidden
    assert_equal({ 'error' => 'You are not authorized to access this page.' }, response.parsed_body)
  end

  test 'MDA-127 a unique-index violation answers 422 without the database message' do
    create_role(name: 'taken')
    post '/api/v2/roles', params: { role: { name: 'taken' } }.to_json, headers: @headers

    assert_response :unprocessable_entity
    assert_equal({ 'error' => 'A record with the same unique values already exists' }, response.parsed_body)
  end

  test 'MDA-127 a foreign-key violation answers 422 The record is still referenced' do
    other = create_user
    RoleUser.create!(user: other, role: create_role)

    delete "/api/v3/users/#{other.id}", headers: @headers

    assert_response :unprocessable_entity
    assert_equal({ 'error' => 'The record is still referenced' }, response.parsed_body)
    assert User.exists?(other.id)
  end

  test 'MDA-127 an unknown model answers 404 Not found' do
    get '/api/v2/nonexistents', headers: @headers

    assert_response :not_found
    assert_equal({ 'error' => 'Not found' }, response.parsed_body)
  end

  test 'MDA-128 an unexpected exception: 500 Internal server error with the request id, message only logged' do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.stub(:logger, logger) do
      post '/api/v2/roles', params: { role: { bogus: 'x' } }.to_json,
                            headers: @headers.merge('X-Request-Id' => 'req-mda-128')
    end

    assert_response :internal_server_error
    assert_equal({ 'error' => 'Internal server error', 'request_id' => 'req-mda-128' }, response.parsed_body)
    assert_includes log.string, 'req-mda-128'
    assert_includes log.string, "unknown attribute 'bogus' for Role."
  end

  test 'MDA-128 a NoMethodError is a 500, never a 404' do
    klass = Class.new(ActionController::API) { include ApiExceptionManagement }

    assert_equal :fivehundred!, klass.new.handler_for_rescue(NoMethodError.new('undefined method'))&.name
  end

  test 'MDA-138 a body that is not valid JSON answers 400, not 500' do
    post '/api/v2/roles', params: '{"role":{"name":"a",', headers: @headers

    assert_response :bad_request
    assert_equal({ 'error' => 'The request body is not valid JSON' }, response.parsed_body)
  end

  test 'MDA-138 a JSON body with a duplicate key answers 400 and logs in nobody' do
    post '/api/v2/authenticate',
         params: %({"auth":{"email":"x@example.com","email":"#{@user.email}","password":"Password1!"}}),
         headers: @headers.except('Authorization')

    assert_response :bad_request
    assert_equal({ 'error' => 'The request body is not valid JSON' }, response.parsed_body)
    assert_nil response.headers['Token']
  end

  def api_error_body(errors)
    controller = Class.new do
      include ApiExceptionManagement

      attr_reader :rendered

      def render(**opts) = (@rendered = opts)
      def head(status) = (@rendered = { status: status })
    end.new
    controller.send(:api_error, status: 422, errors: errors)
    controller.rendered
  end

  test 'MDA-129 api_error: errors, arrays and strings as one string, blank errors as a bare status' do
    role = Role.new.tap { |r| r.errors.add(:base, 'One') && r.errors.add(:base, 'Two') }

    assert_equal({ error: 'One, Two' }, api_error_body(role.errors)[:json])
    assert_equal({ error: 'a, b' }, api_error_body(%w[a b])[:json])
    assert_equal({ error: 'plain' }, api_error_body('plain')[:json])
    assert_equal({ status: 422 }, api_error_body(nil))
  end
end
