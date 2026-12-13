class Api::V2::AuthenticationController < ActionController::API
  include ::ApiExceptionManagement

  # POST /api/v2|v3/authenticate with auth[email] and auth[password]: the user's json_attrs body and
  # the JWT in the Token header (MDA-001). A body without the auth hash is the client's mistake: 400
  # (MDA-006), not a 500.
  def authenticate
    auth = request.parameters["auth"]
    return api_error(status: 400, errors: "auth[email] and auth[password] are required") unless auth.is_a?(Hash)

    command = AuthenticateUser.call(email: auth["email"], password: auth["password"])
    return unless command.success?

    response.headers["Token"] = command.result[:jwt]
    render json: command.result[:user].to_json(User.json_attrs), status: 200
  end
end
