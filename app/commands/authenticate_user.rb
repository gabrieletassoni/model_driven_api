class AuthenticateUser
    class AccessDenied < StandardError
        def message more = "AuthenticationError"
            more
        end
    end
    prepend SimpleCommand
    
    def initialize(*args)
        first_arg = args.first
        if !first_arg[:email].blank? && !first_arg[:password].blank?
            # Stripped and downcased, as Devise and the LDAP path do (MDA-139, #39).
            @email = first_arg[:email].to_s.strip.downcase
            @password = first_arg[:password]
        end
    end
    
    def call
        current_u = api_user
        # A new login retires the user's earlier tokens in single session (MDA-016, #10).
        return {jwt: JsonWebToken.start_session(current_u.id), user: current_u} if current_u.present?

        nil
    end
    
    private
    
    attr_accessor :email, :password
    
    def api_user
        user = local_user if !email.blank? && !password.blank?

        #Try to authenticate the user against LDAP if user is not present at this point
        user = Ldap::Authenticator.new(email: email, password: password).authenticate if user.blank?

        # A locked user is refused like a wrong password, whichever way they authenticated
        # (User#active_for_authentication?, thecore_auth_commons; private ticket 6051).
        raise AccessDenied unless user.present? && user.active_for_authentication?
        
        return user
    end

    # The local user with that email and password, nil otherwise. Case-insensitive on the stored
    # column too: a legacy row saved with capitals (MDA-139).
    def local_user
        user = User.find_by(email: email) || User.where('lower(email) = ?', email).first
        user if user&.authenticate(password).present?
    end
    
end