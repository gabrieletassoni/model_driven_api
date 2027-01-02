class Api::V2::AuthenticationController < ActionController::API
  include ::ApiExceptionManagement

  # Cookie mode: a page not listed in CORS_ORIGINS cannot sign the browser in with an account of its own
  # choosing (MDA-156).
  before_action :reject_unlisted_origin, if: :browser_session?

  # POST /api/v2|v3/authenticate with auth[email] and auth[password]: the user's json_attrs body and
  # the JWT in the Token header (MDA-001), or in the session cookie for a browser in cookie mode
  # (MDA-156). A body without the auth hash is the client's mistake: 400 (MDA-006), not a 500.
  def authenticate
    auth = request.parameters['auth']
    return api_error(status: 400, errors: 'auth[email] and auth[password] are required') unless auth.is_a?(Hash)

    command = AuthenticateUser.call(email: auth['email'], password: auth['password'])
    return unless command.success?

    hand_out(command.result[:jwt])
    render json: command.result[:user].to_json(User.json_attrs), status: 200
  end

  private

  def hand_out(jwt)
    return Api::BrowserSession.store(response, jwt) if browser_session?

    response.headers['Token'] = jwt
  end

  def reject_unlisted_origin
    api_error(status: 403, errors: 'Origin not allowed') unless Api::BrowserSession.listed_origin?(request)
  end

  def browser_session?
    Api::BrowserSession.browser?(request)
  end
end
