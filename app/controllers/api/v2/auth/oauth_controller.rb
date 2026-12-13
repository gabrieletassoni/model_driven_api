module Api::V2::Auth
  class OauthController < ActionController::API
    # OmniAuth strategy names that the web callback (thecore_auth_commons) stores under another
    # provider name: the API must use the same one, or a user linked on the web is not found (#13).
    PROVIDER_NAMES = { "google_oauth2" => "google" }.freeze

    # The identity comes only from request.env['omniauth.auth'], which OmniAuth sets after verifying
    # the login with the provider; never from request parameters, which anyone can send (until
    # 3.12.1 a POST with email= was enough to get that user's JWT).
    def callback
      auth = request.env["omniauth.auth"]
      user = auth&.info && ThecoreAuthCommons.check_user(auth.info.email,
                                                         auth.info.first_name.presence || auth.info.name,
                                                         auth.info.last_name,
                                                         PROVIDER_NAMES.fetch(auth.provider.to_s, auth.provider.to_s),
                                                         uid: auth.uid)

      # A locked user gets the same answer as an unknown one (private ticket 6051).
      unless user&.active_for_authentication?
        return render(json: { error: "User not registered" },
                      status: :unauthorized)
      end

      # One token, the login's body (MDA-020, MDA-021).
      response.set_header("Token", JsonWebToken.start_session(user.id))
      render json: user.to_json(User.json_attrs), status: :ok
    end

    def failure
      render json: { error: "OAuth authentication failed" }, status: :unauthorized
    end
  end
end
