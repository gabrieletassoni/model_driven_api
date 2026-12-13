# frozen_string_literal: true

# Who may read the info endpoints' OpenAPI document and which locale info/translations answers
# (#23), for Api::V2::InfoController (and so v3's).
module ApiOpenapiAccess
  extend ActiveSupport::Concern

  included do
    before_action :authenticate_openapi_request, only: %i[swagger openapi]
  end

  private

  # openapi/swagger need a User (MDA-097): the signed-in Devise session of the same host
  # (thecore_ui_commons' Swagger page fetches the spec same-origin), else the usual JWT check.
  def authenticate_openapi_request
    session_user = request.env['warden']&.user(:user)
    if session_user.respond_to?(:active_for_authentication?) && session_user.active_for_authentication?
      return @current_user = session_user
    end

    authenticate_request
  end

  # The requested locale when available, else it (MDA-101).
  def translations_locale
    locale = params[:locale].to_s
    I18n.available_locales.map(&:to_s).include?(locale) ? locale : :it
  end
end
