# frozen_string_literal: true

# Stub of the host contract behind security.allowed_authorization_headers (MDA-019, ADR 0014 kind C):
# a SimpleCommand named Authorize<Header> whose .call(request) answers a User or fails. This one
# authenticates the user whose id is in the X-Dummy-Machine header (thecore-example-overrides'
# AuthorizeMachine2Machine reads a machine token instead).
class AuthorizeDummyMachine
  prepend SimpleCommand

  def initialize(request)
    @request = request
  end

  def call
    user = User.find_by(id: @request.headers['X-Dummy-Machine']) if @request.headers['X-Dummy-Machine'].present?
    errors.add(:token, 'No machine token') unless user
    user
  end
end
