# The User behind the JWT of a request: `Authorization: Bearer <jwt>` (MDA-008, #16) or, in cookie mode
# and only without that header, the session cookie (Api::BrowserSession, MDA-157); a bare token or another
# scheme is refused like an invalid one. Machine tokens go through the pluggable Authorize<Header> commands
# the controller asks first (MDA-019), never here.
class AuthorizeApiRequest
  prepend SimpleCommand

  BEARER = /\ABearer (\S+)\z/

  def initialize(request = {})
    @request = request
    @headers = request.headers rescue {}
  end

  def call
    api_user
  end

  # The controller logs the command's inspect at debug level: never the request headers (the JWT).
  def inspect
    "#<#{self.class.name} success=#{success?} errors=#{errors.to_h.inspect}>"
  end

  # The JWT this request authenticated with (nil when none): the token a single-session renewal
  # retires (MDA-017).
  attr_reader :token

  # Whether that JWT came in the session cookie, which the browser sends by itself.
  def from_cookie?
    @from_cookie == true
  end

  private

  attr_reader :headers, :request

  def api_user
    # A deleted user's token is just an invalid token (MDA-011); a locked user's gets no answer and
    # no renewed token (private ticket 6051).
    user = User.find_by(id: decoded_auth_token[:user_id]) if decoded_auth_token.present?
    return user if user&.active_for_authentication?

    errors.add(:token, "Invalid or Expired token")
    nil
  end

  def decoded_auth_token
    return @decoded_auth_token if defined?(@decoded_auth_token)

    @token = bearer_token_or_cookie
    @decoded_auth_token = (@token && JsonWebToken.decode(@token) rescue nil)
  end

  # Authorization wins whenever it is sent, also when what it carries is refused.
  def bearer_token_or_cookie
    value = headers["Authorization"]
    return value[BEARER, 1] if value.present?

    cookie = Api::BrowserSession.token(request)
    @from_cookie = cookie.present?
    errors.add(:token, "Missing token") unless cookie
    cookie
  end
end
