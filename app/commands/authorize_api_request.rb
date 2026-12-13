# The User behind the JWT of a request: only `Authorization: Bearer <jwt>` is read (MDA-008, #16);
# a bare token or another scheme is refused like an invalid one. Machine tokens go through the
# pluggable Authorize<Header> commands the controller asks first (MDA-019), never here.
class AuthorizeApiRequest
  prepend SimpleCommand

  BEARER = /\ABearer (\S+)\z/

  def initialize(request = {})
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

  private

  attr_reader :headers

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

    @token = http_auth_header
    @decoded_auth_token = (@token && JsonWebToken.decode(@token) rescue nil)
  end

  def http_auth_header
    value = headers["Authorization"]
    return errors.add(:token, "Missing token") && nil if value.blank?

    value[BEARER, 1]
  end
end
