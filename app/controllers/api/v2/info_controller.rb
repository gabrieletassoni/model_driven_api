# require 'model_driven_api/version'
class Api::V2::InfoController < Api::V2::ApplicationController
  # Info uses a different auth method: username and password
  # version is public; openapi/swagger need a User (MDA-097, #23): a JWT, or the signed-in Devise
  # session of the same host (thecore_ui_commons' Swagger page fetches the spec same-origin).
  skip_before_action :authenticate_request, only: [:version, :swagger, :openapi], raise: false
  before_action :authenticate_openapi_request, only: [:swagger, :openapi]
  skip_before_action :extract_model, except: [:heartbeat, :ntp, :translations], raise: false

  # api :GET, '/api/v2/info/version', "Just prints the APPVERSION."
  def version
    render json: { version: ModelDrivenApi.app_version }.to_json, status: 200
  end

  # api :GET, '/api/v2/info/roles'
  # it returns the roles list
  def roles
    render json: ::Role.all.to_json, status: 200
  end

  # api :GET, '/api/v2/info/heartbeat'
  # Just keeps the session alive by returning a new token
  def heartbeat
    render json: current_user.to_json, status: 200
  end

  # api :GET, '/api/v2/info/ntp'
  # Returns the current server time in utc, to check if the client time is synchronized with the server time
  def ntp
    render json: { server_time_utc: Time.current.utc }.to_json, status: 200
  end

  # GET '/api/v2|v3/info/raw_sql' (host ADR 0048 §9, private ticket 6093): whether raw/sql runs under the
  # thecore_raw role ("full") or without it, so secrets stay readable ("reduced", with the reasons),
  # and whether RAW_SQL_ENFORCE is on. Authenticated: it tells how exposed the installation is.
  def raw_sql
    render json: RawSqlGrants.status, status: 200
  end

  # GET '/api/v2/info/translations'
  def translations
    # An unavailable locale falls back to the default one, it (MDA-101).
    locale = params[:locale].presence&.to_s
    locale = :it unless locale && I18n.available_locales.map(&:to_s).include?(locale)
    render json: I18n.t(".", locale: locale).to_json, status: 200
  end

  # GET '/api/v2/info/schema'
  def schema
    pivot = {}
    # if Rails.env.development?
    #   Rails.configuration.eager_load_namespaces.each(&:eager_load!) if Rails.version.to_i == 5 #Rails 5
    #   Zeitwerk::Loader.eager_load_all if Rails.version.to_i >= 6 #Rails 6
    # end
    ApplicationRecord.subclasses.each do |d|
      # Only if current user can read the model
      if can? :read, d
        model = d.to_s.underscore.tableize
        pivot[model] ||= {}
        d.columns_hash.each_pair do |key, val|
          pivot[model][key] = val.type unless key.ends_with? "_id"
        end
        # Only application record descendants to have a clean schema
        pivot[model][:associations] ||= {
          has_many: d.reflect_on_all_associations(:has_many).map { |a|
            a.name if (((a.options[:class_name].presence || a.name).to_s.classify.constantize.new.is_a? ApplicationRecord) rescue false)
          }.compact,
          has_one: d.reflect_on_all_associations(:has_one).map { |a|
            a.name if (((a.options[:class_name].presence || a.name).to_s.classify.constantize.new.is_a? ApplicationRecord) rescue false)
          }.compact,
          belongs_to: d.reflect_on_all_associations(:belongs_to).map { |a|
            a.name if (((a.options[:class_name].presence || a.name).to_s.classify.constantize.new.is_a? ApplicationRecord) rescue false)
          }.compact,
        }
        pivot[model][:methods] ||= (d.instance_methods(false).include?(:json_attrs) && !d.json_attrs.blank?) ? d.json_attrs[:methods] : nil
      end
    end
    render json: pivot.to_json, status: 200
  end

  # GET '/api/v2/info/schema'
  def openapi
    uri = URI(request.url)
    pivot = {
      "openapi": "3.0.0",
      "info": {
        "title": "#{Settings.ns(:main).app_name} API",
        "description": Api::OpenApi::V2.new(ApplicationRecord.subclasses, request).description,
        "version": "v2",
      },
      "servers": [
        {
          # i.e. "http://localhost:3001/api/v2"
          "url": "#{uri.scheme}://#{uri.host}#{":#{uri.port}" if uri.port.present?}/api/v2",
          "description": "The URL at which this API responds.",
        },
      ],
      # 1) Define the security scheme type (HTTP bearer)
      "components": {
        "securitySchemes": {
          "basicAuth": {
            "type": "http",
            "scheme": "basic",
          },
          "bearerAuth": { # arbitrary name for the security scheme
            "type": "http",
            "scheme": "bearer",
            "bearerFormat": "JWT", # optional, arbitrary value for documentation purposes
          },
        },
      },
      # 2) Apply the security globally to all operations
      "security": [
        {
          "bearerAuth": [], # use the same name as above
        },
      ],
      "paths": Api::OpenApi::V2.new(ApplicationRecord.subclasses, request).generate,
    }

    render json: pivot.to_json, status: 200
  end

  alias swagger openapi

  # GET '/api/v2/info/dsl'
  def dsl
    pivot = {}
    ApplicationRecord.subclasses.each do |d|
      # Only if current user can read the model
      if can? :read, d
        model = d.to_s.underscore.tableize
        pivot[model] = (d.instance_methods(false).include?(:json_attrs) && !d.json_attrs.blank?) ? d.json_attrs : nil
      end
    end
    render json: pivot.to_json, status: 200
  end

  # GET '/api/v2|v3/info/settings': every setting by namespace; a Secret setting keeps its key
  # with a null value, since it is write-only (host ADR 0046 point 10, private ticket 6084).
  def settings
    pivot = ThecoreSettings::Setting.pluck(:ns, :key, :raw).each_with_object({}) do |(ns, key, raw), result|
      (result[ns] ||= {})[key] = ThecoreSettings::Setting.secret_key?(key) ? nil : raw
    end
    render json: pivot.to_json, status: 200
  end

  private

  def authenticate_openapi_request
    session_user = request.env["warden"]&.user(:user)
    return @current_user = session_user if session_user.respond_to?(:active_for_authentication?) && session_user.active_for_authentication?

    authenticate_request
  end
end
