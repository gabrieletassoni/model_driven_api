$:.push File.expand_path("lib", __dir__)

# Maintain your gem's version:
require "model_driven_api/version"

# Describe your gem and declare its dependencies:
Gem::Specification.new do |spec|
  spec.name        = "model_driven_api"
  spec.version     = ModelDrivenApi::VERSION
  spec.authors     = ["Gabriele Tassoni"]
  spec.email       = ["gabriele.tassoni@gmail.com"]
  spec.homepage    = "https://github.com/gabrieletassoni/model_driven_api"
  spec.summary     = "Convention based RoR engine which uses DB schema introspection to create REST APIs."
  spec.description = "Ruby on Rails REST APIs built by convention using the DB schema as the foundation, please see README for mode of use."
  spec.license     = "MIT"

  # Prevent pushing this gem to RubyGems.org. To allow pushes either set the 'allowed_push_host'
  # to allow pushing to a single host or delete this section to allow pushing to any host.
  if spec.respond_to?(:metadata)
    spec.metadata["allowed_push_host"] = "https://rubygems.org"
  else
    raise "RubyGems 2.0 or newer is required to protect against " \
      "public gem pushes."
  end

  spec.files = Dir["{app,config,db,lib}/**/*", "MIT-LICENSE", "Rakefile", "README.md"]

  # The ATOM CI line's Rails line (thecore ADR 0012): the only one this gem is tested on.
  spec.add_dependency "rails", ">= 8.1", "< 8.2"

  # 3.17: ThecoreBackendCommons.jwt_decoder, the WebSocket JWT extension point we register (thecore_backend_commons#12)
  spec.add_dependency "thecore_backend_commons", "~> 3.17" # also ThecoreBackendCommons.smart_merge
  # User#active_for_authentication? refuses locked users (3.7.0): the API login, every JWT request
  # and the OAuth callback rely on it (private ticket 6051). Before it, Devise's default lets everyone in.
  spec.add_dependency "thecore_auth_commons", "~> 3.21" # 3.21.0: oauth_providers with select_account, for the subjects' OAuth sign-in (ADR 0008)
  # OmniAuth's start checks Rails' own CSRF token, the one the page of the subjects' start sends (ADR 0008).
  spec.add_dependency "omniauth-rails_csrf_protection", "~> 2.0"
  # ThecoreSettings::Setting (info/settings, the VAPID key) and Settings (security headers).
  spec.add_dependency "thecore_settings", "~> 3.1"
  # Required in lib/model_driven_api.rb (host models paginate with it, v2 docs name it).
  spec.add_dependency "kaminari", "~> 1.2"
  # OpenStruct (the authentication error passed to unauthenticated!): a bundled gem from Ruby 3.5.
  spec.add_dependency "ostruct"
  # HttpAcceptLanguage::AutoLocale (Api::V2::ApplicationController): the API answers in the client's
  # Accept-Language. Declared here since thecore_backend_commons stops bringing it (model_driven_api#14).
  # https://github.com/iain/http_accept_language
  spec.add_dependency "http_accept_language", "~> 2.1"
  # https://github.com/jwt/ruby-jwt
  spec.add_dependency "jwt", "~> 3.0"

  # https://github.com/nebulab/simple_command
  spec.add_dependency "simple_command", "~> 1.0"

  # https://github.com/activerecord-hackery/ransack
  spec.add_dependency 'ransack', "~> 4.1"
  
  # https://github.com/cyu/rack-cors
  spec.add_dependency 'rack-cors', "~> 2.0"

  # Intelligent Merging (recursive and recognizes types)
  # https://github.com/danielsdeleo/deep_merge
  spec.add_dependency "deep_merge", '~> 1.2'

  # JSON:API serialization (v3)
  spec.add_dependency 'jsonapi-serializer', '~> 2.2'

  # Pagination (v3)
  spec.add_dependency 'pagy', '~> 9.0'

  # PostgreSQL's own parser: raw/sql accepts exactly one plain SELECT (host ADR 0048, private ticket 5835).
  # >= 6.2.5 fixes GHSA-6ggm-xmc9-8ffg (heap overflow in normalize, which we never call anyway).
  # The PostgreSQL driver: SafeSqlExecutor reads the SQLSTATE through PG::Result (raw/sql, #22); the gem
  # is PostgreSQL-only.
  spec.add_dependency "pg", "~> 1.1"
  spec.add_dependency 'pg_query', '>= 6.2.5', '< 7'
end
