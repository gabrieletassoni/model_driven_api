# Request pipeline, controllers and routes

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (entry point, v2/v3 controllers, v2 Ransack search, routes summary). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## Entry point

`lib/model_driven_api.rb` — loads all dependencies and requires the engine. The engine (`lib/model_driven_api/engine.rb`) appends the gem's migrations to the host app and registers the `application/vnd.api+json` MIME type with a parameter parser (symbol key `:json_api` in `ActionDispatch::Request.parameter_parsers`).

`pagy` is explicitly `require`d here (alongside `kaminari`). Pagy is not auto-loaded by Bundler because it is needed the moment `Api::V3::ApplicationController` class body is evaluated — before eager loading runs. Removing `require "pagy"` from this file causes `NameError: uninitialized constant Pagy` on any rake task or server boot that loads the application.

`jsonapi/serializer` is required here for the same reason: a host app gets it only transitively, so `Bundler.require` never loads it, and without the explicit require every `/api/v3` request in a host answered 500 `uninitialized constant Api::V3::SerializerFactory::JSONAPI` (until 3.11.4). The dummy app's Gemfile lists it directly, which auto-requires it and hid the bug in this gem's own tests. `test/lib/self_contained_require_test.rb` loads the gem in a fresh process, as a host does, and asserts its runtime dependencies are defined — add any new runtime dependency's constant there. `thecore_auth_commons` (a direct dependency since 3.14.0, for `User#active_for_authentication?`) is required explicitly too, before `thecore_backend_commons`.

## Controllers (`app/controllers/api/v2/`)

| File | Role |
|---|---|
| `application_controller.rb` | Base controller — auth, model extraction, all CRUD actions |
| `authentication_controller.rb` | `POST /api/v2/authenticate` — email/password → JWT |
| `auth/oauth_controller.rb` | OAuth2 callback for Google/Microsoft. `callback` takes the identity only from `request.env['omniauth.auth']` (set by the OmniAuth middleware on `/auth/:provider/callback`, which routes here directly, not via redirect), never from params (private ticket 5837); the token exchange `exchange_token` was removed in 3.15.0 (private ticket 5860) |
| `auth/subject_oauth_controller.rb` | OAuth2 sign-in of non-User subjects: start (`/api/v2/auth/subject/:provider`, a page that POSTs to OmniAuth), callback (`/auth/subject/:provider/callback`) and failures; all but the start's page redirect to `SUBJECT_OAUTH_RETURN_URL` (ADR 0008, `docs/agents/custom-actions.md`) |
| `info_controller.rb` | `/api/v2/info/*` — version, roles, schema, dsl, swagger, openapi, ntp, heartbeat, translations, settings |
| `raw_controller.rb` | `POST /api/v2/raw/sql` — one plain SELECT through `SafeSqlExecutor` (READ ONLY, limits, errors 400 `{error, reason}`) |

## Controllers (`app/controllers/api/v3/`)

| File | Role |
|---|---|
| `application_controller.rb` | Inherits v2 base — overrides CRUD with JSON:API envelopes, Pagy pagination, `filter[field]` filtering, `sort` ordering |
| `authentication_controller.rb` | Thin subclass of v2 auth controller — provides `POST /api/v3/authenticate` |
| `info_controller.rb` | Inherits v2 info — overrides only `openapi`/`swagger` to call `Api::OpenApi::V3`; all other info actions inherited unchanged |
| `raw_controller.rb` | `GET/POST /api/v3/raw/sql` — same `SafeSqlExecutor`, errors 422/413; returns **plain JSON array** (deliberate JSON:API exception) |
| `users_controller.rb` | Thin subclass of v3 application controller — includes `ApiUserSelfGuard` (`lib/concerns/api_user_self_guard.rb`, shared with v2, 3.25.0): on their own record a user can't change `admin`, `locked`, `role_ids`/`roles` or a hidden secret column, nor delete themselves (403) |

## `Api::V2::ApplicationController` — the core

Every API request goes through `Api::V2::ApplicationController`:

0. Subject sessions (ADR 0007): the `ApiSubjectSessionRequests` concern (`lib/concerns/api_subject_session_requests.rb`), included above `authenticate_request`, drops client-supplied `response_headers`/subject id on custom actions and sets `Access-Control-Allow-Headers` on subject-facing actions; `authenticate_request` hands subject actions to its `authenticate_subject`.
1. `authenticate_request` — resolves `@current_user` via pluggable authorization headers (`Settings.ns(:security).allowed_authorization_headers`) or JWT bearer token. Writes a fresh JWT to the `Token` response header on every successful request (sliding expiration); in cookie mode a browser's session is checked against CSRF and renewed in its cookie instead (`docs/agents/jwt-raw-sql-info-openapi.md`). A locked user's token is refused (401, no renewal: `docs/agents/jwt-raw-sql-info-openapi.md`).
2. `extract_model` — resolves `@model` from the route's `:ctrl`, its `:path`, or the controller name (in that order), never from a query or body parameter of that name (MDA-166). Pulls `@body` from singular/plural model param.
3. `find_record` — called only for show/update/destroy; finds by `params[:id]`.
4. CRUD actions (`index`, `show`, `create`, `update`/`patch`, `destroy`, `update_multi`, `destroy_multi`) — all delegate authorization to CanCan, **on the records** (3.21.0): `show`/`update`/`destroy` authorize the loaded `@record`; `update_multi`/`destroy_multi` authorize every record before touching any (`authorize_each!`); `index` (v2 and v3) lists only `authorized_scope(:index)` = `@model.accessible_by(current_ability, :index)`. CanCanCan ignores a rule's conditions when it authorizes a class, so `authorize! :action, @model` alone let `can :manage, Thing, user_id: user.id` read and write every Thing. `create` authorizes the **built record** and `update` authorizes the record again after assigning the attributes, before `save!` (3.25.0, MDA-036/040/052), so conditions also hold for what is written. Update also authorizes **each attribute it changes** and, before assigning them, each non-column key (association ids, nested attributes, virtual writers) (`assign_authorized!`, the same for `update_multi`, record by record in one transaction), so CanCanCan attribute rules (`can :update, User, [:plant_id], id: user.id`, thecore_auth_commons' self-editable User attributes) are enforced (3.26.0, MDA-141); a rule without attributes allows them all. `id` and `updated_at` are dropped from create/update bodies (`writable_attributes`, MDA-035; `created_at` stays writable for MyShop FE). A v2 create without the singular or plural model key answers 400 (MDA-034). The v2 index count is one SQL `COUNT` (MDA-031); ignored Ransack keys are logged (MDA-032). `update_multi`/`destroy_multi` take `ids` (400 when missing or > 200); `destroy_multi` destroys in one transaction (MDA-043). Abilities without conditions (Role/Permission/Predicate, `can :manage, :all`) match every record and see the same as before. A `can`/`cannot` with a **block** on an `:index`/`:read` action makes `accessible_by` raise: give such rules a hash condition. Covered by `test/requests/api/record_level_authorization_test.rb`.

## `Api::V3::ApplicationController` — JSON:API layer

Inherits from v2; reuses `authenticate_request`, `extract_model`, `find_record`, and all CanCan authorization. Overrides all CRUD actions:

- **`index`** — `filter[field]=value` params (validated against `ransackable_attributes`), `sort=field` / `sort=-field` (comma-separated, validated against `ransortable_attributes`; other fields are ignored, private ticket 6313), Pagy pagination via `page[number]` + `page[size]` (at most `MODEL_DRIVEN_API_MAX_PAGE_SIZE`, default 1000; a page past the last is empty, no Pagy overflow extra so the host's Pagy default is untouched). Client mistakes (`filter` not a hash, bad page params, unknown `include`) answer 400 naming the parameter (3.25.0, MDA-047..049). Response: `{ data: […], meta: { total: N } }`.
- **`show`** — `{ data: { id:, type:, attributes: {} } }`.
- **`create`** — reads attributes from `params[:data][:attributes]`. Response: 201 + resource object.
- **`update`/`patch`** — reads attributes from `params[:data][:attributes]`. Response: 200 + resource object.
- **`destroy`** — 204 No Content.

**Sideloading (hybrid)** — default sideloads come from `json_attrs[:include]` keys. The client overrides with `?include=assoc1,assoc2`; passing `?include=` (empty string) suppresses all sideloads. Implemented in `requested_includes` / `default_includes`.

**Sparse fieldsets** — `?fields[type]=field1,field2` narrows the attributes returned per type. Passed to the serializer as `fields: { type: [:field1, :field2] }`. Implemented in `sparse_fields` / `serializer_opts`.

## Ransack-powered search (`index`) — v2 only

`GET /api/v2/:model?q[field_predicate]=value` or `POST /api/v2/:model/search`.  
Pagination via `page` + `per`. Count-only via `count=true`.  
Field selection via `a` or `json_attrs` (mirrors Rails `as_json` DSL: `only`, `except`, `methods`, `include`). Either must be a hash (`?a[only][]=id`): a scalar or an array answers 400 `{"error": "The a parameter must be a hash, e.g. a[only][]=id"}` in every environment, from the `reject_non_hash_json_attrs` before_action, before anything is saved (private ticket 6258). It runs where `reads_json_attrs?` is true: every custom action plus index, show, create and update/patch in v2 (a plain destroy renders no record), custom actions only in v3. A new action that calls `json_attrs` must be added there. What the client may ask for follows the conventions of `Api::V2::RequestJsonAttrs` (ADR 0006, private ticket 6285): real associations only, never a hidden attribute, `methods` declared by the model or written in the app/thecore gems and run read-only; refused names are dropped and logged, the response stays 200.

## Routes summary

```
# V2 (plain JSON, Ransack-powered)
POST   /api/v2/authenticate
GET    /api/v2/info/version|roles|heartbeat|ntp|translations|schema|dsl|settings|raw_sql|swagger|openapi
GET    /api/v2/raw/sql
POST   /api/v2/raw/sql
GET    /api/v2/auth/:provider           → triggers OmniAuth
POST   /api/v2/auth/:provider/callback
GET    /api/v2/auth/subject/:provider?challenge=  → page that POSTs to /auth/subject/:provider (only with SUBJECT_OAUTH_RETURN_URL)
GET|POST /auth/subject/:provider/callback         → redirect to the app (same)
GET    /api/v2/:ctrl/custom_action/:action_name(/:id)
POST   /api/v2/:ctrl/custom_action/:action_name
...    (PUT/PATCH/DELETE custom actions)
POST   /api/v2/:ctrl/search
GET    /api/v2/*path(/:id)              → CRUD index / show
POST   /api/v2/*path                    → CRUD create
PUT|PATCH /api/v2/*path/:id(/multi)     → CRUD update / bulk update
DELETE /api/v2/*path/:id(/multi)        → CRUD destroy / bulk destroy

# V3 (JSON:API-compliant)
POST   /api/v3/authenticate             → same plain JSON as v2 (Token header)
GET    /api/v3/info/version|roles|heartbeat|ntp|translations|schema|dsl|settings|raw_sql|swagger|openapi
GET    /api/v3/raw/sql                  → SQL escape hatch (plain JSON, not JSON:API)
POST   /api/v3/raw/sql
GET    /api/v3/:ctrl/custom_action/:action_name(/:id)
POST   /api/v3/:ctrl/custom_action/:action_name
...    (PUT/PATCH/DELETE custom actions — plain JSON response, not JSON:API)
GET|POST|PATCH|DELETE /api/v3/users(/:id) → explicit resource; guarded against self-demotion
GET    /api/v3/*path/:id               → CRUD show
GET    /api/v3/*path                   → CRUD index (filter/sort/page params)
POST   /api/v3/*path                   → CRUD create
PATCH|PUT /api/v3/*path/:id           → CRUD update (PUT documented as an alias)
DELETE /api/v3/*path/:id               → CRUD destroy (204 No Content)
```
