# AGENTS.md — model_driven_api

Orientation guide for AI agents working in this repository.

## What this codebase is

A Rails engine gem that auto-generates a full REST API at `/api/v2/` (plain JSON, Ransack-powered) and `/api/v3/` (JSON:API-compliant) by introspecting ActiveRecord models at runtime. No per-model controller or serializer files are needed in the host application. Authorization is delegated to CanCan; authentication is JWT-based with sliding token renewal.

## Repository map

```
app/
  commands/
    authenticate_user.rb          # simple_command: email/password → JWT
    authorize_api_request.rb      # simple_command: JWT header → User
  controllers/api/v2/
    application_controller.rb     # all CRUD logic + auth hooks (plain JSON)
    authentication_controller.rb
    auth/oauth_controller.rb      # Google/Microsoft OAuth2
    auth/subject_oauth_controller.rb # the same for non-User subjects: start, callback, failures (ADR 0008)
    info_controller.rb            # meta endpoints (schema, openapi, heartbeat …)
    raw_controller.rb             # one SELECT via SafeSqlExecutor; returns { result: … }
  controllers/api/v3/
    application_controller.rb     # JSON:API CRUD; inherits v2 auth + model extraction
    authentication_controller.rb  # thin subclass — POST /api/v3/authenticate
    info_controller.rb            # inherits v2 info; overrides openapi/swagger for v3 spec
    raw_controller.rb             # one SELECT via SafeSqlExecutor; returns plain JSON array
config/
  routes.rb                       # /api/v2/* and /api/v3/* routes
  initializers/
    cors_api_thecore.rb           # rack-cors: /api/*, /cable, /rails/active_storage/* + Active Storage under routes_prefix, origins from CORS_ORIGINS
    auto_include_json.rb
    wrap_parameters.rb
    time_with_zone.rb
lib/
  model_driven_api.rb             # gem entrypoint, requires everything
  model_driven_api/
    engine.rb                     # Rails::Engine; appends migrations;
                                  # registers :json_api MIME type + parser
    version.rb                    # VERSION constant
  api/
    resource_attribute_set.rb     # Struct: resolves json_attrs[:only/:except/:methods/:include] once
    model_resolver.rb             # resolves @model from params; raises ModelResolver::NotFound
    custom_action_dispatcher.rb   # dispatches ?do= (also ?do=<name>-<token>) and /custom_action/ requests
    browser_session.rb            # Session mode, the session cookie and its CSRF check (ADR 0009)
    subject_session.rb            # sessions for non-User API subjects (ADR 0007)
    subject_oauth.rb              # their OAuth sign-in (ADR 0008)
    subject_login_code.rb         # its one-time login codes (ADR 0008)
    open_api/
      base.rb                     # shared type helpers: compute_type, create_properties_from_model
      v2.rb                       # generates v2 OpenAPI paths (extract from InfoController)
      v3.rb                       # generates v3 OpenAPI paths (JSON:API envelopes, filter/sort/page)
    v3/
      serializer_factory.rb       # lazy JSONAPI::Serializer generation; delegates attrs to ResourceAttributeSet
  json_web_token.rb               # JWT encode/decode
  safe_sql_executor.rb            # raw/sql: pg_query check + READ ONLY run
  raw_sql_grants.rb               # thecore_raw role and its grants (rake thecore:db:raw_grants)
  non_crud_endpoints.rb           # base class for Endpoints::* modules
  endpoint_validation_error.rb
  concerns/
    api_exception_management.rb          # rescue_from helpers (every env but development)
    model_driven_api_application_record.rb  # ransackable_* methods
    model_driven_api_user.rb             # User concern (json_attrs, used_tokens)
    model_driven_api_role.rb             # Role concern (json_attrs)
db/migrate/                       # used_tokens and subject_login_codes tables, raw/sql grants
docs/
  adr/
    0001-jsonapi-serializer.md    # JSON:API envelope choice
    0002-serializer-factory.md    # lazy serializer generation
    0003-jsonapi-query-params.md  # filter/sort/page over Ransack predicates
    0004-v3-raw-sql-returns-plain-json.md  # plain JSON exception for SQL endpoint
    0007-sessions-for-non-user-subjects.md # subject sessions, subject actions
    0008-oauth-sign-in-for-non-user-subjects.md # their OAuth sign-in, login codes
    0009-browser-sessions-in-an-httponly-cookie.md # Session mode: cookie or legacy
    0010-registered-devices-sign-in-with-a-key.md # Registered devices: WebCrypto key and challenge (not implemented yet)
  prd-api-v3.md                   # full PRD for v3
```

## How the v2 request pipeline works

```
Request
  └─ authenticate_request       resolves @current_user from JWT or custom headers
  └─ extract_model              delegates to Api::ModelResolver.resolve → @model (or 404)
  └─ find_record (show/update/destroy only)  @record = @model.find(id)
  └─ action (index/show/create/update/destroy …)
       └─ authorize! via CanCan
       └─ check_for_custom_action  delegates to Api::CustomActionDispatcher.call
       └─ Ransack query (index)
       └─ render json: …, status: …
  └─ response.set_header("Token", fresh_jwt)   sliding expiration (cookie mode: CSRF check in
                                authenticate_request, then the session cookie instead, ADR 0009)
```

## How the v3 request pipeline works

```
Request
  └─ authenticate_request       (inherited from v2)
  └─ extract_model              (inherited from v2)
  └─ find_record (show/update/destroy only)  (inherited from v2)
  └─ action (index/show/create/update/destroy)
       └─ authorize! via CanCan
       └─ check_for_custom_action  delegates to Api::CustomActionDispatcher.call (plain JSON response)
       └─ apply_filters (filter[field]=value, validated against ransackable_attributes)
       └─ apply_sorting (sort=field / sort=-field, comma-separated)
       └─ pagy(scope, page: N, limit: N)      Pagy 9 pagination
       └─ serializer_opts builds include: + fields: from request params
            └─ requested_includes: ?include= overrides json_attrs[:include] keys (hybrid sideloading)
            └─ sparse_fields:      ?fields[type]=f1,f2 → { type: [:f1, :f2] }
       └─ SerializerFactory.serializer_for(@model).new(records, **serializer_opts).serializable_hash
       └─ render json: { data: …, meta: { total: N } }, status: …
  └─ response.set_header("Token", fresh_jwt)   (inherited from v2)
```

## Where to add things

| Task | Where |
|---|---|
| Add a CRUD endpoint for a new model | Include `ModelDrivenApiApplicationRecord` in `ApplicationRecord` — the engine picks it up automatically for both v2 and v3 |
| Override JSON shape for a model (v2) | Define `cattr_accessor :json_attrs; self.json_attrs = { only: […] }` on the model, or use `ModelDrivenApi.smart_merge` with a concern |
| Override JSON:API attributes (v3) | Same `json_attrs[:only]` — `SerializerFactory` reads it at first request and caches the serializer class |
| Add a custom action (simple) | Class method `def self.custom_action_foo(params)` on the model — works in v2 and v3 (plain JSON response in both) |
| Add a custom action (with OpenAPI docs) | Subclass `NonCrudEndpoints` as `Endpoints::MyModel` — works in v2 and v3 |
| Let a non-User party call some actions | Configure `Api::SubjectSession` and declare `subject_action` / `subject_login_action` (ADR 0007, `docs/agents/custom-actions.md`) |
| Add a new auth header type | Implement a `simple_command` class named `Authorize<HeaderName>`, register its name in `Settings.ns(:security).allowed_authorization_headers` |
| Restrict/expand CORS | `config/initializers/cors_api_thecore.rb` |

## Critical constraints

- **Do not use strong parameters** — `params` is overridden to `request.parameters`. All params are open by design; authorization is enforced by CanCan at the action level.
- **`update` and `patch` are the same method** — aliased. Do not add separate logic without aliasing it too.
- **OAuth routes are conditional** — gated on `ThecoreAuthCommons.oauth_vars?`. Never assume they are present.
- **Token blacklisting is opt-in** — only active when `ALLOW_MULTISESSIONS=false`. Code that touches `UsedToken` must not break when `ALLOW_MULTISESSIONS` is unset or `"true"`.
- **`SafeSqlExecutor` is SELECT-only** — it validates and raises `ArgumentError` on anything else. Never bypass it for the raw SQL endpoint.
- **`json_attrs` deep-merge, not replace** — always use `ModelDrivenApi.smart_merge(existing, additions)` when composing `json_attrs` across concerns; plain `merge` or `=` will silently drop fields from other concerns.
- **`Api::ResourceAttributeSet.for(model)` is the single source of truth** for resolving `only:`/`except:`/`methods:`/`include:`. Do not inline this resolution in new code — use the struct.
- **`Api::ModelResolver.resolve` returns `nil` for model-less controllers** — it raises `NotFound` only when a class is resolved but is not an AR model. Info/utility controllers (`heartbeat`, `ntp`, `translations`) call `extract_model` and get `@model = nil`; they do not 404.
- **`Api::CustomActionDispatcher.name`** — the route's action on a `/custom_action/` path, which wins; else the action of `?do=<name>-<token>` is `<name>` (the machine token after the dash is read by thecore-example-overrides' `AuthorizeMachine2Machine`, not here). A user's JWT is read only from `Authorization: Bearer` or, in cookie mode and without that header, from the session cookie.
- **`Api::OpenApi::V2/V3` own all OpenAPI path logic** — do not add path-generation code back into the info controllers; extend the generator classes instead.
- **`pagy` must be explicitly `require`d in `lib/model_driven_api.rb`** — `Api::V3::ApplicationController` calls `include Pagy::Backend` at class-body evaluation time, before Bundler's auto-require runs. Without `require "pagy"` in the entrypoint, any rake task or boot that loads the app raises `NameError: uninitialized constant Pagy`. The declared gemspec dependency (`pagy ~> 9.0`) alone is not sufficient.
- **`SerializerFactory` caches by class name** — once `Api::V3::RoleSerializer` (or any `<Model>Serializer`) is set in the `Api::V3` namespace it is never regenerated. Changes to `json_attrs` at runtime are not reflected until the process restarts.
- **`SerializerFactory` handles both `only:` and `except:`** — when `json_attrs[:only]` is absent, attributes are derived from `column_names - json_attrs[:except]`. Do not assume `only:` is always set; `ModelDrivenApiRole` and `ModelDrivenApiUser` use `except:`.
- **`append_migrations` uses `==`, not `.match`** — `engine.rb` guards with `app.root.to_s == root.to_s`. A substring `.match` caused the dummy app (a subdirectory of the engine) to skip appending the gem's own migrations.
- **`ApiExceptionManagement` answers in every environment but development** (3.25.0, MDA-126): tests assert real statuses; development shows Rails' error page. A 500 never carries the exception's message (MDA-128).
- **MIME type parser key is a Symbol** — `ActionDispatch::Request.parameter_parsers[:json_api]` (not `Mime[:json_api]`). The hash uses Symbol keys, not Mime::Type objects.
- **v3 raw SQL returns plain JSON** — no `result` key required, no JSON:API envelope. This is a deliberate exception to JSON:API compliance (ADR 0004).
- **Custom action responses in v3 are plain JSON** — the dispatcher returns `[true, body, status]`; the controller serializes with `body.to_json(json_attrs)`. No JSON:API envelope is applied.

## Patterns to recognise

### SerializerFactory (v3)

```ruby
serializer = Api::V3::SerializerFactory.serializer_for(Role)
hash = serializer.new(records, include: [:users], fields: { roles: [:name] }).serializable_hash
# { data: [{ id: "1", type: "roles", attributes: { name: "Admin" }, relationships: { users: … } }],
#   included: [{ id: "2", type: "users" }] }
```

The factory reads `json_attrs` once and generates a class that includes `JSONAPI::Serializer`:
- `only:` → column attributes directly; absent → `column_names - except:`
- `methods:` → block-form `attribute` using `object.send(method_name)` — **`send`, not `public_send`** (private methods like `assets_paths` injected by `thecore_backend_commons`)
- `include:` → nested serializer per association, registered with the correct macro from `reflect_on_all_associations`; nested serializers are flat (no recursive sideloads)

Nested serializers are cached as `<AssocModel>For<ParentModel>Serializer`. The factory never regenerates a constant once set.

### NonCrudEndpoints pattern (v2)

```ruby
class Endpoints::MyModel < NonCrudEndpoints
  self.desc 'MyModel', :my_action, {
    get: { summary: "…", tags: ["MyModel"], responses: { 200 => {…} } }
  }

  def my_action(params)
    [{ key: "value" }, 200]
  end
end
```

`NonCrudEndpoints#initialize` dispatches to the named instance method (`desc` is documentation only, no validation; 3.25.0). The `result` attribute holds the return value. The controller reads `result` after instantiation.

### Custom action via class method (v2)

```ruby
class MyModel < ApplicationRecord
  def self.custom_action_report(params)
    [{ total: count }, 200]
  end
end
```

Called at `GET /api/v2/my_models?do=report`.

### json_attrs concern composition

```ruby
module Concerns::Api::MyModel
  extend ActiveSupport::Concern
  included do
    cattr_accessor :json_attrs
    self.json_attrs = ModelDrivenApi.smart_merge((json_attrs || {}), {
      only: [:id, :name, :status],
      methods: [:computed_field],
      include: { items: { only: [:id, :code] } }
    })
  end
end
```

## Environment variables

| Variable | Default | Effect |
|---|---|---|
| `SESSION_TIMEOUT_IN_MINUTES` | `31` | JWT expiry window |
| `SECRET_KEY_BASE` | (Rails credentials win over it; with neither, Rails' own `secret_key_base`) | JWT signing key |
| `ALLOW_MULTISESSIONS` | `"true"` | `"false"` enables token blacklisting via `used_tokens` |
| `THECORE_SESSION_MODE` | `legacy` | `cookie`: browsers hold the session in an `HttpOnly` cookie; needs exact `CORS_ORIGINS` (ADR 0009). Any other value stops the boot |
| `ENTRA_CLIENT_ID/SECRET/TENANT_ID` | — | Enables Microsoft OAuth routes |
| `GOOGLE_CLIENT_ID/SECRET` | — | Enables Google OAuth routes |
| `SUBJECT_OAUTH_RETURN_URL` | unset (off) | OAuth sign-in of non-User subjects: the app the browser goes back to (ADR 0008) |
| `RAILS_RELATIVE_URL_ROOT` | `/` | Scope prefix for all routes |
| `CORS_ORIGINS` | unset (any origin) | Mandatory in cookie mode, without `*`. Comma-separated origins allowed cross-origin on `/api/*`, `/cable`, `/rails/active_storage/*` (3.25.0) and the Active Storage routes under `config.active_storage.routes_prefix` (`/blobs/*`, `/disk/*`, `/representations/*` with prefix `/`, 3.25.2) |
| `MODEL_DRIVEN_API_MAX_PAGE_SIZE` | `1000` | Largest v3 `page[size]` (3.25.0) |
| `RAW_SQL_ALLOW_REDUCED` | unset | `true`: raw/sql runs under reduced protection instead of answering `protection_reduced` (3.25.0) |

## Testing

Tests live in `test/` (minitest only, Dummy app on PostgreSQL). Run `bundle exec rake test` from the gem root (`docs/agents/testing.md`).

Key test locations:
- `test/lib/api/v3/serializer_factory_test.rb` — 17 unit tests for `SerializerFactory` (only:, except:, methods:, include:, nested serializers, memoization, host-app override)
- `test/requests/api/v3/roles_test.rb` — 26 integration tests for the full v3 CRUD + auth stack: index/show/create/patch/delete, pagination, filtering, sorting, sparse fieldsets, hybrid sideloading

### Test infrastructure gotchas

- **Schema is generated, not hand-maintained.** `test/dummy/db/schema.rb` is derived from the dependency chain migrations (`thecore_auth_commons`, `thecore_settings`, `model_driven_api`, `active_storage`). Regenerate with `RAILS_ENV=test bundle exec rake db:migrate db:schema:dump`. Never add host-app models (e.g. `Article`, `Plant`) to the dummy app; use models from the dependency chain (`Role`, `User`).
- `test/test_helper.rb` re-overrides `Ability#initialize` to grant `can :manage, :all`. The permissions tables exist but are empty; without this patch `ThecoreAuthCommonsCanCanCanConcern` would resolve zero abilities for every user.
- The `application/vnd.api+json` body parser must be tested via `params: payload.to_json` with `"Content-Type" => "application/vnd.api+json"` headers — integration tests honour this.

## Security scanning and agent skills

See `docs/agents/security-scanning.md` and the "Agent skills" section of `CLAUDE.md`; topic detail lives in the `docs/agents/` files `CLAUDE.md` points to. Issues live in this repository's GitHub Issues (`docs/agents/issue-tracker.md`), and the skills come from the `mattpocock-skills` plugin on the host, never vendored here.
