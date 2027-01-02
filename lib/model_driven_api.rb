require "endpoint_validation_error"
require "non_crud_endpoints"
# Its own runtime dependency (User#active_for_authentication?, check_user, Ldap::Authenticator):
# required here rather than trusted to come through thecore_backend_commons.
require "thecore_auth_commons"
require "thecore_backend_commons"
# OmniAuth checks Rails' CSRF token at the start of a sign-in (Api::V2::Auth::SubjectOauthController).
require "omniauth/rails_csrf_protection"
# HttpAcceptLanguage::AutoLocale, included by Api::V2::ApplicationController (model_driven_api#14).
require "http_accept_language"
require "rack/cors"
require "ransack"
require "jwt"
require "json_web_token"
require "kaminari"
require "pagy"
# jsonapi-serializer backs every /api/v3 response (Api::V3::SerializerFactory). A host gets it
# only transitively, so Bundler.require never loads it: without this require every v3 request
# answered 500 "uninitialized constant Api::V3::SerializerFactory::JSONAPI".
require "jsonapi/serializer"
# require "multi_json"
require "simple_command"

require "concerns/api_exception_management"
require "concerns/api_subject_session_requests"
require "concerns/api_user_self_guard"
require "concerns/api_openapi_access"

require "deep_merge/rails_compat"

require "model_driven_api/engine"
require "model_driven_api/current"

require "safe_sql_executor"
require "raw_sql_grants"
require "api/hidden_secrets"
require "api/resource_attribute_set"
require "api/v2/request_json_attrs"
require "api/model_resolver"
require "api/custom_action_dispatcher"
require "api/browser_session"
require "api/subject_session"
require "api/subject_oauth"
# On first use: an ActiveRecord class, which must not load ActiveRecord::Base while the app boots.
Api.autoload :SubjectLoginCode, "api/subject_login_code"
require "api/open_api/base"
require "api/open_api/v2"
require "api/open_api/v3"
require "api/v3/serializer_factory"

module ModelDrivenApi
  UTC_ZONE_NAMES = %w[UTC Etc/UTC].freeze

  # The paths CORS opens to other origins (MDA-134), under RAILS_RELATIVE_URL_ROOT.
  CORS_PATHS = %w[/api/* /cable /rails/active_storage/*].freeze
  # Active Storage's default routes prefix, and the routes under it a frontend fetch()es: the blob
  # redirect, the Disk service file it redirects to, and variant representations.
  ACTIVE_STORAGE_DEFAULT_PREFIX = "/rails/active_storage".freeze
  ACTIVE_STORAGE_CORS_ROUTES = %w[blobs disk representations].freeze

  # The paths CORS covers (MDA-134, #38): CORS_PATHS under +root+ (RAILS_RELATIVE_URL_ROOT), plus
  # the Active Storage routes under the host's +active_storage_prefix+
  # (config.active_storage.routes_prefix, which thecore_backend_commons sets to
  # RAILS_RELATIVE_URL_ROOT: "/" or "" give /blobs/*, /disk/*, /representations/*). nil or the
  # default prefix add nothing: /rails/active_storage/* already covers them.
  def self.cors_paths(root:, active_storage_prefix:)
    root = root.to_s.chomp("/")
    paths = CORS_PATHS.map { |path| "#{root}#{path}" }
    prefix = active_storage_prefix.nil? ? ACTIVE_STORAGE_DEFAULT_PREFIX : active_storage_prefix.to_s.chomp("/")
    return paths if prefix == ACTIVE_STORAGE_DEFAULT_PREFIX

    (paths + ACTIVE_STORAGE_CORS_ROUTES.map { |route| "#{prefix}/#{route}/*" }).uniq
  end

  # The entries of CORS_ORIGINS (comma-separated exact origins).
  def self.cors_origins
    ENV["CORS_ORIGINS"].to_s.split(",").map(&:strip).reject(&:empty?)
  end

  # Whether a cross-origin request from +origin+ is allowed: CORS_ORIGINS unset, blank or containing
  # `*` means any origin.
  def self.cors_origin_allowed?(origin)
    allowed = cors_origins
    allowed.empty? || allowed.include?("*") || allowed.include?(origin.to_s)
  end

  # The host app's deployed version: the `version` file in its root (Thecore release convention —
  # CI builds and deploys when it changes; the image is `ADD . /app`, so it ships in Rails.root).
  # nil when the app has no such file. Served by GET /api/v2|v3/info/version.
  def self.app_version
    file = Rails.root.join("version")
    file.file? ? file.read.strip.presence : nil
  end

  # Raises unless the app is UTC-only: +time_zone+ is config.time_zone, +db_zone+ is
  # config.active_record.default_timezone (nil = Rails' default, :utc). Called at boot by
  # ModelDrivenApi::Engine's :enforce_utc_time_zone initializer.
  def self.enforce_utc!(time_zone, db_zone = nil)
    unless UTC_ZONE_NAMES.include?(time_zone.to_s)
      raise ArgumentError, "model_driven_api requires config.time_zone to be UTC (got #{time_zone.inspect}). " \
                           "The backend is UTC-only; localize dates in the frontend instead."
    end
    return if db_zone.nil? || db_zone.to_sym == :utc

    raise ArgumentError, "model_driven_api requires config.active_record.default_timezone to be :utc " \
                         "(got #{db_zone.inspect})."
  end

  # Kept for the many existing callers (host apps, myapp, ...): the implementation lives in
  # thecore_backend_commons (ThecoreBackendCommons.smart_merge), which this gem depends on, so
  # that lower-layer gems can compose json_attrs without referencing this gem.
  def self.smart_merge src, dest
    ThecoreBackendCommons.smart_merge(src, dest)
  end
end
