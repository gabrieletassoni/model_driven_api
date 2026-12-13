# Behaviour inventory: model_driven_api

- **ATOM**: model_driven_api, release line 3 (3.24.1)
- **Last full audit**: none (full audit drafted 2026-12-13, to confirm seam by seam)
- **Seams**: [Authentication and JWT](#authentication-and-jwt) · [WebSocket JWT decoder registration](#websocket-jwt-decoder-registration) · [API v2 CRUD and search](#api-v2-crud-and-search) · [API v3 JSON:API](#api-v3-jsonapi) · [Custom actions and subject sessions](#custom-actions-and-subject-sessions) · [PushSubscriber endpoints](#pushsubscriber-endpoints) · [raw/sql](#rawsql) · [info and OpenAPI](#info-and-openapi) · [Serialization options and hidden secrets](#serialization-options-and-hidden-secrets) · [Error answers](#error-answers) · [Boot-time invariants and host-wide configuration](#boot-time-invariants-and-host-wide-configuration)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `MDA-`, to
confirm with the first seam). Inventory, tests and code change in the same commit.

The draft revises the header's first seam map: "Custom actions and PushSubscriber endpoints" is split
in two (the PushSubscriber actions are a product of their own, with their own callers), and two seams
are added that the old map had no place for: [Error answers](#error-answers) (`ApiExceptionManagement`,
which every controller includes) and the host-wide configuration this engine installs at boot
(CORS, parameter wrapping, the global serializer prepends), folded into the boot-time seam.

**How the values were obtained.** Every literal value below that is not marked *read from the code*
comes from probes run in the Dummy app on PostgreSQL (scratch database `mda_draft_probe_1213`,
3.24.1 at `416c084`), with Rails' exception rendering off: in the test environment
`ApiExceptionManagement` registers no handler (MDA-126), so an entry gives the production answer
(from the handler the exception selects) and, where it matters, the exception the probe saw.

Callers outside this gem (all eleven release/3 hosts resolve model_driven_api 3.24.1): the IMAS
MyTask host (`backend`) and the hosts in `vendor/hosts` (mydeli-default, mydeli-luxottica,
myiot-default, myprint-default, mytask-default, mytrack-default, mywarehouse-bancolini,
mywarehouse-default, mywarehouse-depetro, mywarehouse-imas), the ATOMs they bundle, and the frontends
on Bancolini's GitLab: MyDeli FE (project 128), MyWarehouse FE (203), MyTask planner (238), MyTask
maintenance (250), MyPrint (187), spot-auth (225). No frontend calls `/api/v3/` or `info/openapi`.
Each seam names the call sites it serves.

## Authentication and JWT

How a caller becomes `current_user`. Entry points: `POST /api/v2|v3/authenticate`
(`app/controllers/api/v2/authentication_controller.rb`, `app/controllers/api/v3/authentication_controller.rb`
is an empty subclass) through `AuthenticateUser` (`app/commands/authenticate_user.rb`); every other
request through `Api::V2::ApplicationController#authenticate_request` (pluggable
`Authorize<Header>` commands, then `AuthorizeApiRequest`, `app/commands/authorize_api_request.rb`)
and its sliding renewal; `JsonWebToken` (`lib/json_web_token.rb`); single sessions through `UsedToken`
(`app/models/used_token.rb`, migrations `20210519145438_create_used_tokens.rb` and
`20210528111450_rename_valid_to_is_valid_in_used_token.rb`, `has_many :used_tokens` from
`ModelDrivenApiUser`); the OAuth callback (`app/controllers/api/v2/auth/oauth_controller.rb`, routes
drawn only when `ThecoreAuthCommons.oauth_vars?`). Internal: `check_authorization`; the unused local
`current_user = @current_user`. The failed-login limit on `/api/` is thecore_auth_commons' Rack
middleware, not this gem's. Subject sessions are in [Custom actions and subject sessions](#custom-actions-and-subject-sessions).

Callers: every frontend logs in with `POST /api/v2/authenticate` and reads the `Token` header
(MyDeli FE `src/store/thecore/auth.js:9`, MyWarehouse FE `src/store/thecore/tables.js:11`, MyTask
planner `src/contexts/data/DataContext.jsx:115`, MyTask maintenance
`src/contexts/communications/CommunicationsContext.jsx:162`, MyPrint `src/store/thecore/auth.js:10`,
spot-auth `public/config.json`); thecore-spot-overrides seeds
`security.allowed_authorization_headers = "Machine2Machine"` (`db/seeds.rb:7`) and ships
`AuthorizeMachine2Machine` (`app/commands/authorize_machine_2_machine.rb`), the only pluggable
command; the hosts' `authentication_flows_test.rb` and IMAS `test/integration/locked_user_test.rb`,
`machine_token_auth_test.rb`; myiot's ability `can :manage, UsedToken, user_id: user.id`
(`config/initializers/abilities.rb:11`). Deploy configuration: `ALLOW_MULTISESSIONS` is `"true"` in
every compose file (spot-imas mytask and mywarehouse, thecore_devcontainer, mywarehouse-depetro);
`SESSION_TIMEOUT_IN_MINUTES=120` on Labs mytrack and mywarehouse-imas; `SECRET_KEY_BASE_PREVIOUS`
and its window come from thecore_devcontainer's `installation-secrets.sh`.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-001 | host contract | proposed | existing, not id-named: `test/requests/api/v3/authentication_test.rb`, `test/requests/api/v2/locked_user_test.rb` |
| MDA-002 | host contract | proposed | existing, not id-named: `test/requests/api/v3/authentication_test.rb` |
| MDA-003 | security | proposed | existing, not id-named: `test/requests/api/v2/locked_user_test.rb`, `test/lib/concerns/api_exception_management_test.rb` |
| MDA-004 | security | proposed | existing, not id-named: `test/requests/api/v2/locked_user_test.rb` |
| MDA-005 | external integrations | proposed | existing, not id-named: `test/requests/api/v2/locked_user_test.rb` |
| MDA-006 | other | proposed | |
| MDA-007 | host contract | proposed | existing, not id-named: `test/requests/api/v2/secret_key_rotation_test.rb` |
| MDA-008 | security | proposed | |
| MDA-009 | security | proposed | existing, not id-named: `test/requests/api/v3/roles_test.rb` |
| MDA-010 | security | proposed | |
| MDA-011 | security | proposed | |
| MDA-012 | security | proposed | existing, not id-named: `test/requests/api/v2/locked_user_test.rb` |
| MDA-013 | other | proposed | |
| MDA-014 | security | proposed | existing, not id-named: `test/lib/json_web_token_test.rb` |
| MDA-015 | security | proposed | existing, not id-named: `test/lib/json_web_token_test.rb`, `test/requests/api/v2/secret_key_rotation_test.rb` |
| MDA-016 | security | proposed | |
| MDA-017 | data integrity | proposed | |
| MDA-018 | security | proposed | |
| MDA-019 | host contract | proposed | |
| MDA-020 | security | proposed | |
| MDA-021 | security | proposed | |
| MDA-022 | other | proposed | |
| MDA-023 | security | proposed | existing, not id-named: `test/requests/api/oauth_routes_test.rb` |

**MDA-001 Login.** Given a user `user1@example.com` with password `password123`, when
`POST /api/v2/authenticate` with `auth[email]` and `auth[password]`, then 200, a `Token` header with
an HS256 JWT `{user_id: 1, exp: <now + SESSION_TIMEOUT_IN_MINUTES>}`, and the body
`user.to_json(User.json_attrs)`: `id, email, created_at, admin, locked, auth_source,
admin_granted_by_ldap, oauth_provider, oauth_uid, locked_by_ldap, assets_paths, rich_content_html,
roles` (no `encrypted_password`, `lock_version`, `updated_at`, nor Devise's tracking columns).

**MDA-002 v3 login is the v2 one.** Given the same user, when `POST /api/v3/authenticate`, then the
same plain JSON body and `Token` header as MDA-001, not a JSON:API envelope.

**MDA-003 Wrong credentials.** Given a wrong password, an unknown email, or a blank email or password,
when `POST /api/v2|v3/authenticate`, then `AuthenticateUser::AccessDenied`: in production 401
`{"error":"AuthenticationError"}` with `WWW-Authenticate: Token realm=Application`, no `Token`
header (in test and development the exception propagates).

**MDA-004 A locked user cannot log in.** Given a user with `locked: true` and the right password (or
authenticated by LDAP), when `POST /api/v2/authenticate`, then the same answer as MDA-003
(`User#active_for_authentication?`, thecore_auth_commons).

**MDA-005 LDAP fallback.** Given no local user with that email, or a wrong local password, when
logging in, then `Ldap::Authenticator.new(email:, password:).authenticate` (thecore_auth_commons) is
asked, also with a blank email or password; the user it returns gets a token if active.

**MDA-006 A body without `auth`.** Given `POST /api/v2/authenticate` with `email` at the top level
(no `auth` key), then `NoMethodError` (`undefined method '[]' for nil`): in production 500
`{"error":"undefined method '[]' for nil"}`.

**MDA-007 Sliding renewal.** Given any request authenticated as a User (JWT or a pluggable command),
when it passes authentication, then the response carries `Token` with a new JWT for that user
expiring `SESSION_TIMEOUT_IN_MINUTES` from now, and `params[:current_user_id]` is the user's id
(whatever the client sent under that name).

**MDA-008 Where the token is read.** Given a valid JWT, when it is sent in `Authorization` as
`Bearer <jwt>`, `Token <jwt>` or bare `<jwt>`, then all three authenticate (200): the last
space-separated word is the token. A token in a query parameter is never read.

**MDA-009 Refused tokens.** Given no `Authorization` header, then 401
`{"error":"Token Missing token, Token Invalid or Expired token"}` with
`WWW-Authenticate: Token realm=Application`; given a garbled token, an expired one, one signed with
another key, an `HS512` token signed with the right key, or an unsigned `alg: none` token, then 401
`{"error":"Token Invalid or Expired token"}`; no `Token` header in either case.

**MDA-010 A token without `exp`.** Given an HS256 token signed with the app's key carrying
`{user_id: 1}` and no `exp`, when it is sent, then 200: it never expires.

**MDA-011 The token of a deleted user.** Given a valid JWT whose `user_id` no longer exists, when it
is sent, then `ActiveRecord::RecordNotFound` is not caught by the command: in production 404
`{"error":"Couldn't find User with 'id'=3"}` instead of 401.

**MDA-012 A locked user's live token.** Given a JWT issued before the user was locked, when it is sent
after the lock, then 401 `{"error":"Token Invalid or Expired token"}` and no `Token` header; while
the user is unlocked the same token is served and renewed.

**MDA-013 Session length.** Given `SESSION_TIMEOUT_IN_MINUTES` unset, then tokens expire after 31
minutes; given `"120"`, after 120; given a non-integer such as `"abc"` (`to_i` = 0), then every token
is issued already expired (`exp` = now) and the login's token answers 401 at once.

**MDA-014 Signing key and algorithm.** Tokens are HS256, signed with
`Rails.application.credentials.secret_key_base`, else `ENV["SECRET_KEY_BASE"]`; only HS256 verifies
(MDA-009).

**MDA-015 Key rotation window.** Given `SECRET_KEY_BASE_PREVIOUS` and
`SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT` an ISO 8601 time in the future, when a token signed with the
previous key arrives, then it is accepted (200) and renewed with the current key; given a past,
missing or unparsable window end (`"garbage"`), then 401. Only a bad signature falls back: an
expired token stays expired.

**MDA-016 Single session (`ALLOW_MULTISESSIONS="false"`).** Given single session, then every encoded
token is stored in `used_tokens` (`is_valid: true`), a token absent from it or `is_valid: false` is
refused (401), and a login sets every earlier token of that user `is_valid: false`. *Today* (#10):
the login invalidates its own token too, so the JWT returned by `POST /api/v2/authenticate` answers
401 on first use; a token renewed later is valid until the next login. No deploy sets single
session today.

**MDA-017 Single session keeps every renewal.** Given single session, then each authenticated
response stores one more `used_tokens` row (probe: `[[1,false],[1,true],[2,true],[1,true]]` after a
login and two renewals); nothing prunes them, and renewed tokens stay valid until the next login.

**MDA-018 What turns single session on.** Only the exact string `"false"` does; unset, `"true"`,
`"FALSE"` or `"0"` mean multiple sessions, and then nothing is stored in `used_tokens`.

**MDA-019 Pluggable authorization headers.** Given
`Settings.ns(:security).allowed_authorization_headers = "Machine2Machine"`, when a request arrives,
then `AuthorizeMachine2Machine.call(request)` is asked first and its user, if any, is the caller
(renewal as MDA-007); otherwise the JWT. The setting empty: JWT only. A name with a space
(`" Bogus"`) raises `NameError` (`wrong constant name Authorize Bogus`) on every request: 500.

**MDA-020 OAuth callback.** Given `ThecoreAuthCommons.oauth_vars?`, when OmniAuth completes and calls
`GET|POST /auth/:provider/callback` (or `/api/v2/auth/:provider/callback`), then the identity comes
only from `request.env["omniauth.auth"]` (`check_user(email, first_name || name, last_name,
auth.provider)`, no `uid:`, #13): an active user gets 200 with `render json: user` (Devise's default
serializable hash, not `json_attrs`) and a `Token` header; no user, a refused one or a locked one gets
401 `{"error":"User not registered"}`. Without the env vars the routes don't exist.

**MDA-021 OAuth callback in single session.** Given `ALLOW_MULTISESSIONS="false"`, when the callback
issues a token, then `JsonWebToken.encode` has already stored it, so the following
`UsedToken.create!(token:)` hits the unique index on `token`: `RecordNotUnique`, 422
`{"error":"A record with the same unique values already exists"}` in production (*read from the code*,
not probed: the route needs the OAuth env vars at boot).

**MDA-022 OAuth failure and start.** `GET /api/v2/auth/failure` → 401
`{"error":"OAuth authentication failed"}`; `/auth/failure` redirects there; `GET /api/v2/auth/:provider`
redirects to `/auth/:provider` (OmniAuth).

**MDA-023 No token exchange.** `POST /api/v2|v3/auth/jwt` → 404 (removed in 3.15.0, host Odoo #5860).

**Open questions**

1. MDA-006, a login body without `auth` answers 500. Options: **(a) ★ recommended**: 400
   `{"error":"auth[email] and auth[password] are required"}` (a client mistake is not a server error);
   (b) 401 as a wrong login; (c) keep.
2. MDA-008, any scheme or none is accepted before the token. Options: **(a) ★ recommended**: keep (the
   frontends and m2m clients send `Bearer`, the cost of being lenient is nil since the JWT is the
   secret); (b) accept only `Bearer`, 401 otherwise.
3. MDA-010, a token without `exp` never expires. Only the app's key can sign one, so it is a hardening
   point. Options: **(a) ★ recommended**: require `exp` (`required_claims: ["exp"]`): every token this
   gem issues has one, nothing breaks; (b) keep.
4. MDA-011, a deleted user's token answers 404. Options: **(a) ★ recommended**: 401
   `{"error":"Token Invalid or Expired token"}` (`find_by`), so the client logs in again instead of
   reading a missing resource; (b) keep.
5. MDA-013, a non-integer `SESSION_TIMEOUT_IN_MINUTES` silently makes every token expired. Options:
   **(a) ★ recommended**: fall back to 31 with a warning, as `RAW_SQL_*` caps do (MDA-092); (b) refuse
   to boot; (c) keep.
6. MDA-016 (#10), single session: the login invalidates its own token. Options: **(a) ★ recommended**:
   invalidate the previous tokens before encoding the new one (or `where.not(token:)`), as #10 says;
   (b) drop single session altogether (no deploy uses it, MDA-017 and MDA-116 show its cost);
   (c) keep.
7. MDA-017, single session stores every renewal forever. Options: **(a) ★ recommended**: on each
   renewal store the new token and invalidate the one just used, and delete invalid or expired rows
   (one session = one live token); (b) delete expired rows only; (c) keep.
8. MDA-019, a space in `allowed_authorization_headers` takes the whole API down. Options:
   **(a) ★ recommended**: strip each name and skip blanks, and log (not raise) a name without a command;
   (b) strip only; (c) keep.
9. MDA-020 (#13), the API OAuth callback matches by email only and passes `google_oauth2` where the web
   callback passes `google`. Options: **(a) ★ recommended**: do #13: `uid: auth.uid` and the web's
   provider names (requires thecore_auth_commons >= 3.16.0), so a user linked on the web is found by
   the API; (b) keep email-only.
10. MDA-020, the callback renders `user` with the default serializer, while the login renders
    `User.json_attrs`. Options: **(a) ★ recommended**: the same body as MDA-001; (b) keep.
11. MDA-021, OAuth in single session always 422. Options: **(a) ★ recommended**: drop the
    `create!` (encode already stores it) and the second encode for the header (one token);
    (b) keep, since no deploy uses single session.

## WebSocket JWT decoder registration

`lib/model_driven_api/engine.rb` initializer `register_jwt_decoder` sets
`ThecoreBackendCommons.jwt_decoder = ->(token) { JsonWebToken.decode(token) }` (thecore ADR 0014
kind B, released as a pair with thecore_backend_commons 3.17.0). Caller:
thecore_backend_commons' `ApplicationCable::Connection` (`config/initializers/concern_cable_connection.rb:24-49`:
`?token=` or the `Authorization` header, m2m digest first, then the decoder, then `User.find_by`).
mydeli-*, myiot and myprint hosts don't bundle thecore_backend_commons' cable connection. The Dummy
app's `app/channels/application_cable/` are real Action Cable classes.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-024 | host contract | proposed | existing, not id-named: `test/channels/application_cable/connection_test.rb` |
| MDA-025 | security | proposed | existing, not id-named: `test/channels/application_cable/connection_test.rb` |

**MDA-024 The registered decoder.** Given the engine booted, then
`ThecoreBackendCommons.jwt_decoder.call(token)` is `JsonWebToken.decode(token)`: a hash with
`user_id` for a valid token; for an invalid one it raises (`JWT::DecodeError` and subclasses, or
`RuntimeError "Token is invalidated by new login"` in single session), which the connection treats as
a refusal.

**MDA-025 The WebSocket accepts what REST accepts.** Given single session, when a WebSocket connects
with a token a newer login invalidated, then it is rejected, and with one still valid in
`used_tokens` it connects; given the previous-key window open (MDA-015), a token signed with
`SECRET_KEY_BASE_PREVIOUS` connects.

## API v2 CRUD and search

The catch-all REST API on every concrete ActiveRecord model: routes in `config/routes.rb` (namespace
`api/v2`, `format: :json`), `Api::V2::ApplicationController` (`index`, `show`, `create`,
`update`/`patch`, `update_multi`, `destroy`, `destroy_multi`, `authorized_scope`,
`authorize_each!`, `find_record`, `extract_model`, `create_once`, `existing_by_creation_key`,
`render_existing`, `params` = `request.parameters`), `Api::ModelResolver` (`lib/api/model_resolver.rb`),
`Api::V2::UsersController` (`resources :users`), `HttpAcceptLanguage::AutoLocale`. Internal and unused:
`class_exists?` (no caller). Ransack's `ransackable_*` are in
[Serialization options and hidden secrets](#serialization-options-and-hidden-secrets).

Callers: every frontend's generic table store (MyDeli FE and MyWarehouse FE `src/store/thecore/tables.js`,
the MyTask planner and maintenance apps, MyPrint), always on v2. mytask's Gantt controllers
subclass `Api::V2::ApplicationController` (`app/controllers/api/v2/gantt/{gantt,task,link}_controller.rb`,
routes `api/v2/gantt`; task and link skip `extract_model`/`find_record` and scope with `accessible_by`).
`creation_key`: mytask `Report` (`subtask_code`) and `FreeReport` (`free_task_id`). Abilities with
conditions the per-record checks serve: myiot (`can :manage, Thing, user_id:`), mytask
(`can :read, Todo, todo_assignees: { user_id: }`).

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-026 | security | proposed | existing, not id-named: `test/requests/api/unknown_path_test.rb` |
| MDA-027 | other | proposed | |
| MDA-028 | security | proposed | existing, not id-named: `test/requests/api/record_level_authorization_test.rb` |
| MDA-029 | host contract | proposed | existing, not id-named: `test/requests/api/v2/index_empty_collection_test.rb` |
| MDA-030 | host contract | proposed | |
| MDA-031 | other | proposed | |
| MDA-032 | host contract | proposed | existing, not id-named: `test/requests/api/record_level_authorization_test.rb` |
| MDA-033 | security | proposed | existing, not id-named: `test/requests/api/record_level_authorization_test.rb` |
| MDA-034 | data integrity | proposed | |
| MDA-035 | security | proposed | |
| MDA-036 | security | proposed | |
| MDA-037 | data integrity | proposed | existing, not id-named: `test/requests/api/v2/idempotent_create_test.rb` |
| MDA-038 | security | proposed | |
| MDA-039 | data integrity | proposed | |
| MDA-040 | security | proposed | existing, not id-named: `test/requests/api/record_level_authorization_test.rb` |
| MDA-041 | data integrity | proposed | |
| MDA-042 | data integrity | proposed | existing, not id-named: `test/requests/api/v2/roles_destroy_test.rb` |
| MDA-043 | security | proposed | existing, not id-named: `test/requests/api/record_level_authorization_test.rb` |
| MDA-044 | security | proposed | |
| MDA-045 | security | proposed | |
| MDA-046 | other | proposed | existing, not id-named: `test/requests/api/v2/accept_language_test.rb` |

**MDA-026 Which path is a model.** Given `GET /api/v2/<segment>`, then the first path segment
(classified, e.g. `roles` → `Role`) must name a concrete ActiveRecord class: an unknown name
(`nonexistents`), a non-ActiveRecord class (`strings`) or an abstract one (`application_records`)
answers 404 `{"error":"StandardError"}`, and the class is only inspected, never instantiated
(GET `/api/v2/tempfiles` used to create a temp file, 3.13.1). POST answers the same.

**MDA-027 Extra path segments.** Given `GET /api/v2/roles/foo/bar`, then it is `show` of `Role` with
id `"bar"` (`*path` = `roles/foo`): in production 404 `Couldn't find Role with 'id'="bar"`.

**MDA-028 Index lists only readable records.** Given an ability with conditions
(`can :read, Role, role_users: { user_id: user.id }`), when `GET /api/v2/roles`, then only the records
`accessible_by(current_ability, :index)` are listed and counted, each once; Ransack's `q` applies on
top; with no `:index` rule on the model at all, `authorize! :index, Role` refuses first (403).

**MDA-029 Index statuses and Content-Range.** Given two roles, when `GET /api/v2/roles`, then 200 with
the array and `Content-Range: roles 0-0/2`; with `page=1&per=1`, the first record and
`Content-Range: roles 0-0/2`; `per` defaults to Kaminari's 25. An empty result answers 404 with `[]`
unless `always_ok` is present (then 200).

**MDA-030 Count only.** Given `count=true` and no `page`, then 200 `{"count":2}`; with no match 200
`{"count":0}` (never the empty-collection 404). `page` wins over `count`.

**MDA-031 Index loads every matching record.** Given any index request, then the matching records are
loaded in full to count them (`@q.result.length`) before the page is read.

**MDA-032 Ransack search.** Given `q[name_eq]=Role 5` on `GET /api/v2/roles` or the same `q` in the body
of `POST /api/v2/roles/search`, then only matching records; `q[s]=name desc` sorts. A predicate on an
attribute that is not ransackable (`q[nonexistent_eq]=1`, `q[encrypted_password_start]=$`) is
silently ignored: the unfiltered list.

**MDA-033 Show.** Given a record the caller may `show`, when `GET /api/v2/roles/1`, then 200
`record.to_json(json_attrs)`; a record outside the caller's conditions → 403
`{"error":"You are not authorized to access this page."}`; a missing id → 404
`{"error":"Couldn't find Role with 'id'=\"999999\""}` (the lookup runs before the check).

**MDA-034 Create body.** Given `POST /api/v2/roles`, then the attributes come from `params[:role]`,
else `params[:roles]`; with neither (e.g. a JSON body `{"name":"x"}`, wrapped by Rails under
`application`), `Role.new(nil)`: a record with every attribute at its default is saved, 201
`{"id":3,"name":null,...}`.

**MDA-035 Create assigns any column.** Given `role[id]=424242`, then the record is created with id
424242 (201); any column can be set (ids, timestamps, foreign keys, flags) since strong parameters are
off; an unknown attribute (`role[bogus]`) raises `ActiveModel::UnknownAttributeError`: 500
`{"error":"unknown attribute 'bogus' for Role."}`.

**MDA-036 Create authorizes the class.** Given `can :manage, PushSubscriber, user_id: user.id`, when
the user `POST`s a PushSubscriber with `user_id` of another user, then 201 and the record belongs to
the other user (CanCanCan ignores conditions on a class); given only `can :read` on it, 403.

**MDA-037 Idempotent create (`creation_key`).** Given a model with `self.creation_key = %i[subtask_code]`
and a record with that key, when a `POST` repeats the key, then nothing is created and 200 with the
existing record (the repeated body is ignored), only if the caller may `show` it (403 otherwise); a
racing insert stopped by the unique index answers the same; a key with a `nil` value is never looked
up; a fresh key answers 201.

**MDA-038 Validation and uniqueness on create.** Given an invalid record, then 422 with
`errors.full_messages.join(", ")`; given a unique-index violation (`role[name]` already taken, no
model validation), then 422 `{"error":"A record with the same unique values already exists"}` (the
database message only in the log).

**MDA-039 Update.** Given `PUT` or `PATCH /api/v2/roles/1` with `role[name]=upd`, then the record is
checked with `authorize! :update` as loaded, updated with `update!`, 200 with the record. A stale
`lock_version` → 409 `{"error":"Attempted to update a stale object: Role."}`.

**MDA-040 Update checks the record only before the change.** Given
`can :manage, PushSubscriber, user_id: user.id` and the user's own subscriber, when `PUT` sets
`push_subscriber[user_id]` to another user, then 200 and the record now belongs to the other user.

**MDA-041 Update and destroy many.** Given `PUT|PATCH /api/v2/roles/<any>/multi?ids=1,2` with a
`role` body, then the `:id` segment is ignored, the class and then every record are authorized before
anything changes (one refused → 403, nothing changed), each record is updated with `update!`, and 200
`["1","2"]`. Without `ids` → `NoMethodError` (`undefined method 'split' for nil`), 500.

**MDA-042 Destroy.** Given a record the caller may destroy, when `DELETE /api/v2/roles/1`, then 200
with an empty body; a destroy blocked by `restrict_with_error` or a `before_destroy` guard answers 422
with the record's error messages in every environment, and the record stays.

**MDA-043 destroy_multi never destroys.** Given `DELETE /api/v2/roles/<any>/multi?ids=3` and an
ability allowing it, then after the checks `Relation#destroy!` does not exist: `NoMethodError`
(`undefined method 'destroy!' for an instance of ActiveRecord::Relation`), 500, nothing destroyed. A
refused record still answers 403 first.

**MDA-044 v2 users: the self-demotion guard.** Given the caller's own id, when `PUT|PATCH
/api/v2/users/<own id>` carries `user[admin]` or `user[locked]`, then 403
`{"error":"You cannot demote yourself"}`; when the body has no `user` key, or on
`DELETE /api/v2/users/<own id>`, the guard itself raises `NoMethodError` (`undefined method 'keys'
for nil`): 500. Other users' records are not guarded.

**MDA-045 v2 users: other own-record writes.** Given an ability that lets a user update their own User,
when `PATCH /api/v2/users/<own id>` with `user[role_ids][]=<any role id>`, then 200 and the user has
that role; with `user[encrypted_password]=plain`, the column is stored as `plain` (the user can no
longer log in).

**MDA-046 Answers in the client's language.** Given `Accept-Language: en` (or `it`), then
`I18n.locale` follows it for the request (validation messages in that language).

**Open questions**

1. MDA-026 and MDA-127, an unknown model answers 404 with the body `{"error":"StandardError"}`.
   Options: **(a) ★ recommended**: `{"error":"Not found"}`; (b) keep.
2. MDA-031, every index loads all matching records just to count them. Options: **(a) ★ recommended**:
   count with SQL (`@q.result.count`, a `distinct` count when the scope joins), load only the page;
   (b) keep.
3. MDA-032, an unknown or refused Ransack predicate returns the unfiltered list. Options: (a) keep
   (Ransack's default; frontends may send stale filters); **(b) ★ recommended**: keep the list, but
   log the ignored keys once per request (a mistyped filter that returns every row is hard to see);
   (c) 400 (`ignore_unknown_conditions: false`), which may break frontends.
4. MDA-034, a create whose body has no model key saves an all-default record. Options:
   **(a) ★ recommended**: 400 `{"error":"The body must carry the attributes under role"}` when neither
   key is present; (b) also accept the Rails-wrapped `application` key; (c) keep.
5. MDA-035, a client can set any column, `id` and timestamps included. Options: (a) keep (the
   frontends rely on writing foreign keys and flags; abilities decide what a user can touch);
   **(b) ★ recommended**: drop `id`, `created_at`, `updated_at` from create and update bodies (never
   legitimate from a client, and they break sequences and audit); (c) a per-model writable list.
6. MDA-036 and MDA-040, create authorizes the class and update authorizes the record only before the
   change, so a user limited to their own records can create or move records into someone else's
   name. Options: **(a) ★ recommended**: authorize the built record on create
   (`authorize! :create, @model.new(@body)`), and on update authorize again after assigning the
   attributes, before saving (CanCanCan's own pattern); (b) only the create half; (c) keep.
7. MDA-043, `destroy_multi` always answers 500. Options: **(a) ★ recommended**: fix it (destroy each
   authorized record in one transaction, 200 with the ids, 422 if one is blocked); (b) drop the route
   (no frontend call site found); (c) keep.
8. MDA-041, `update_multi` without `ids` answers 500. Options: **(a) ★ recommended**: 400
   `{"error":"ids is required"}`; (b) keep.
9. MDA-044, the v2 self-guard answers 500 on a self-delete and on a body without `user`, while v3 lets
   a user delete themselves (MDA-055). Options: **(a) ★ recommended**: one rule for v2 and v3: a user
   can't change their own `admin`/`locked` nor delete themselves (403), and a missing body key is no
   error; (b) only fix the 500 (self-delete allowed in both); (c) keep.
10. MDA-045, the self-guard covers `admin` and `locked` only: `role_ids` (privilege escalation where
    abilities allow self-update) and `encrypted_password` (written raw) pass. Options:
    **(a) ★ recommended**: the guard also refuses `role_ids`/`roles` and every `Api::HiddenSecrets`
    column of User on self-update (403), and the password changes only through `password`/
    `password_confirmation` (Devise hashes it); (b) only `role_ids`; (c) keep and leave it to abilities.

## API v3 JSON:API

JSON:API on the same models: `Api::V3::ApplicationController` (`index`, `show`, `create`,
`update`/`patch`, `destroy`, `apply_filters`, `apply_sorting`, `page_number`, `page_size`,
`jsonapi_attributes`, `requested_includes`, `default_includes`, `sparse_fields`, `serializer_opts`,
`render_existing`), `Api::V3::UsersController`, v3 routes, `application/vnd.api+json` parsing
(boot seam). Serializers come from `Api::V3::SerializerFactory`
([Serialization](#serialization-options-and-hidden-secrets)). Authentication, model resolution and
`find_record` are v2's.

Callers: no frontend calls `/api/v3/` (GitLab search, default branches; MyReservation and MyTask FE
repositories not indexed). The v3 contract is held by this gem's tests and ADRs 0001-0005 only.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-047 | security | proposed | existing, not id-named: `test/requests/api/record_level_authorization_test.rb`, `test/requests/api/hidden_secrets_test.rb` |
| MDA-048 | other | proposed | existing, not id-named: `test/requests/api/v3/roles_test.rb` |
| MDA-049 | other | proposed | existing, not id-named: `test/requests/api/v3/roles_test.rb` |
| MDA-050 | other | proposed | existing, not id-named: `test/requests/api/v3/roles_test.rb` |
| MDA-051 | data integrity | proposed | existing, not id-named: `test/requests/api/v3/roles_test.rb` |
| MDA-052 | security | proposed | |
| MDA-053 | other | proposed | existing, not id-named: `test/requests/api/v3/roles_test.rb` |
| MDA-054 | data integrity | proposed | existing, not id-named: `test/requests/api/v3/roles_test.rb` |
| MDA-055 | security | proposed | |
| MDA-056 | data integrity | proposed | existing, not id-named: `test/requests/api/v3/idempotent_create_test.rb` |
| MDA-057 | security | proposed | |

**MDA-047 Index filters and sort.** Given `GET /api/v3/roles`, then only `accessible_by(:index)`
records; `filter[name]=x` matches exactly, `filter[name][]=a&filter[name][]=b` matches either; a
filter on a field outside `ransackable_attributes` (`filter[encrypted_password]`) is ignored;
`sort=-name,bogus` orders by `name` descending and ignores fields outside
`ransortable_attributes` ∩ columns. `filter=abc` (not a hash) → `NoMethodError` (`undefined method
'each' for an instance of String`), 500.

**MDA-048 Index envelope and pagination.** Given one role, then 200
`{"data":[{"id":"10","type":"roles","attributes":{...},"relationships":{...}}],"included":[],"meta":{"total":1}}`;
empty → 200 `{"data":[],"included":[],"meta":{"total":0}}` (never 404). `page[number]` defaults to
1, `page[size]` to Pagy's 20, with no upper bound (`page[size]=100000` accepted);
`page[size]=0` or `page[number]=0` → `Pagy::VariableError`, a page past the last
(`page[number]=99`) → `Pagy::OverflowError`: 500.

**MDA-049 Sideloading and sparse fieldsets.** Given `json_attrs[:include]` on the model (Role:
`users` with `only: [:id]`), then those relationships are sideloaded in `included` by default;
`include=` (empty) drops `included`; `include=users` chooses; `include=bogus` (or any association the
serializer doesn't declare, e.g. `used_tokens` on users) → `JSONAPI::Serializer::UnsupportedIncludeError`
(`bogus is not specified as a relationship on Api::V3::RoleSerializer`), 500.
`fields[roles]=name` returns only `name` in `attributes`.

**MDA-050 Show.** Given `GET /api/v3/roles/10`, then 200 `{"data":{...},"included":[...]}` after
`authorize! :show` on the record; missing → 404 as MDA-033.

**MDA-051 Create.** Given `POST /api/v3/roles` with `{"data":{"attributes":{"name":"v3new"}}}`, then 201
with the resource; any column is assignable (as MDA-035); with no `data` at all, an all-default record
is saved, 201 `{"data":{"id":"12","type":"roles","attributes":{"name":null,...}}}`.

**MDA-052 v3 create authorizes the class.** Given `can :manage, PushSubscriber, user_id: user.id`, when
`POST /api/v3/push_subscribers` with another user's `user_id`, then 201 (as MDA-036).

**MDA-053 Update and destroy.** Given `PATCH` (and also `PUT`, routed though the OpenAPI spec documents
only PATCH) `/api/v3/roles/10` with `data.attributes`, then 200 with the resource;
`DELETE /api/v3/roles/10` → 204 with no body; a blocked destroy (`RecordNotDestroyed`) → 422 in
production; a foreign-key violation → 500 (MDA-128).

**MDA-054 v3 ignores `a`.** Given `?a=x` on a v3 CRUD action, then it is ignored (200); only v3 custom
actions read `a`/`json_attrs` (400 if not a hash, MDA-107).

**MDA-055 v3 users: the self-demotion guard.** Given the caller's own id, when `PATCH|PUT
/api/v3/users/<own id>` carries `data.attributes.admin` or `.locked`, then 403
`{"error":"You cannot demote yourself"}`; `DELETE /api/v3/users/<own id>` is not guarded (the user can
delete themselves; in the Dummy app the `role_users` foreign key stops it with 500). Deleting another
user: 204. `GET /api/v3/users/new` (a `resources` route) is `show` of id `"new"`: 404.

**MDA-056 Idempotent create in v3.** As MDA-037, the existing record answered 200 in a JSON:API
envelope.

**MDA-057 v3 shows more of a User than v2.** Given a User, then v3 `attributes` include Devise's
`remember_created_at`, `sign_in_count`, `current_sign_in_at`, `last_sign_in_at`,
`current_sign_in_ip`, `last_sign_in_ip` (v3 reads `json_attrs`, not Devise's `serializable_hash`),
which v2 leaves out; `encrypted_password` is in neither (MDA-123).

**Open questions**

1. MDA-047, MDA-048, MDA-049, client mistakes answer 500 (`filter` not a hash, page 0, a page past the
   end, an unknown `include`). Options: **(a) ★ recommended**: 400 with a JSON:API-style
   `{"error": "..."}` naming the parameter, and a page past the end answers 200 with empty `data`
   (`overflow: :empty_page`); (b) only the 400s; (c) keep.
2. MDA-048, `page[size]` has no upper bound. Options: **(a) ★ recommended**: cap it (e.g. 1000, a
   `max_limit` setting) and say so in the OpenAPI spec; (b) keep.
3. MDA-053, PUT works on v3 but is undocumented. Options: (a) drop the PUT routes (ADR says PATCH
   only); **(b) ★ recommended**: keep PUT as an alias and document it (no client to break, harmless);
   (c) keep as is.
4. MDA-055, v3 lets a user delete themselves, v2 answers 500 (MDA-044). Same decision as v2 question 9.
5. MDA-057, v3 exposes Devise's sign-in tracking (IPs, counts) by default, v2 doesn't. Options:
   **(a) ★ recommended**: make v3's default attributes match v2's (leave out what the model's default
   `serializable_hash` leaves out, secrets or not), still selectable on request where v2 allows it;
   (b) keep (no v3 client yet).

## Custom actions and subject sessions

Actions that are not CRUD: `Api::CustomActionDispatcher` (`lib/api/custom_action_dispatcher.rb`:
`call`, `action?`, `endpoint_action?`, `extract_bearer`), `NonCrudEndpoints`
(`lib/non_crud_endpoints.rb`: `public_action`, `subject_action`, `subject_login_action`,
`forget_subject_action`, the registries, `desc`/`definitions`, `validate_request`; `get_type` is
private and unused), `check_for_custom_action`, `custom_action?`, `public_custom_action?`,
`endpoint_model_name` (v2 controller), the custom-action routes (`/:ctrl/custom_action/:action_name(/:id)`
in v2 and v3, all verbs), `ApiSubjectSessionRequests` (`lib/concerns/api_subject_session_requests.rb`),
`Api::SubjectSession` (`lib/api/subject_session.rb`, ADR 0007), `EndpointValidationError`
(`lib/endpoint_validation_error.rb`), and the shipped sample `Endpoints::TestApi`/`TestApi`
(`app/models/endpoints/test_api.rb`, `app/models/test_api.rb`).

Callers. `NonCrudEndpoints` subclasses with actions: IMAS host `Endpoints::Task#progress`,
`Endpoints::Report#pdf`, `Endpoints::FreeReport#pdf` (`config/initializers/*_concern.rb`, own checks
through `PdfActionAuthorization` / `User.find(params[:current_user_id])`) and the public
`Endpoints::PushSubscriber#server_time_zone`; mytask `Task#set_assistants`, `Task#deep_destroy`,
`TimeTable#worked_hours` and the five `analytics_*` (own checks), `Assignment#bulk_update_position`
(no check); mywarehouse-imas `Pick#bulk_create`, `Package#save_pdf_report_to_smb_share`;
mywarehouse-depetro nine `bulk_upsert` and `Stock#get_actual_stock`; thecore-tracker-interfaces
`get_announcements`, `set_antenna_power`; thecore-tracker-models `ProjectRow#bulk_insert`;
thecore-tracker-tracks five `Track` actions; thecore_print_commons `Printer#print_single_barcode` and
zpl_management's four printer actions (added by `include`, so absent from OpenAPI's
`instance_methods(false)`); myiot `CollectedDatum#injest_data`; connector-bancolini-dynamicsnav
`NavSyncRun#start_item_sync` (own `authorize!`). Class-method actions: mydeli_models
`custom_action_bulk_update_rows`, `custom_action_bulk_update_signatures` (no check). Subject sessions:
mydeli-luxottica only (`config/initializers/employee_session.rb`: finder, `id_param =
:current_employee_id`, `key_purpose`; `Endpoints::Employee` `request_otp`, `verify_otp` (sets
`params[:response_headers]`), `packages`; `lib/employee_session_token.rb`). Frontends: MyDeli FE
`tables.js:244`, MyWarehouse FE `tables.js:440`, MyTask planner (worked hours, Gantt, push,
analytics), MyTask maintenance (report, free report, free task, messages, push).

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-058 | host contract | proposed | existing, not id-named: `test/requests/api/v2/push_subscriber_test.rb`, `test/requests/api/v2/json_attrs_param_test.rb` |
| MDA-059 | security | proposed | |
| MDA-060 | host contract | proposed | |
| MDA-061 | security | proposed | existing, not id-named: `test/requests/api/v2/push_subscriber_test.rb` |
| MDA-062 | security | proposed | |
| MDA-063 | other | proposed | |
| MDA-064 | security | proposed | |
| MDA-065 | security | proposed | existing, not id-named: `test/requests/api/subject_actions_test.rb` |
| MDA-066 | security | proposed | existing, not id-named: `test/requests/api/subject_actions_test.rb`, `test/requests/api/subject_session_refusals_test.rb` |
| MDA-067 | host contract | proposed | existing, not id-named: `test/requests/api/subject_actions_test.rb` |
| MDA-068 | security | proposed | existing, not id-named: `test/requests/api/subject_actions_test.rb` |
| MDA-069 | security | proposed | existing, not id-named: `test/lib/api/subject_session_test.rb` |
| MDA-070 | host contract | proposed | existing, not id-named: `test/requests/api/subject_session_refusals_test.rb` |
| MDA-071 | security | proposed | existing, not id-named: `test/requests/api/subject_session_refusals_test.rb` |
| MDA-072 | other | proposed | existing, not id-named: `test/lib/non_crud_endpoints_test.rb` |
| MDA-073 | other | proposed | |
| MDA-074 | security | proposed | |

**MDA-058 Two ways to call an action.** Given `Endpoints::TestApi#test(params)` returning
`[{message:, params:}, 200]`, when `GET /api/v2/test_api/custom_action/test` (or `/api/v3/...`, or any
verb on `/:ctrl/custom_action/:action_name/:id`), then 200 with `body.to_json(json_attrs)` as plain
JSON (never JSON:API) and the action's status (200 when it returns none); the same through
`GET /api/v2/test_apis?do=test` on any CRUD route (`?do=` also reaches `self.custom_action_<name>(params)`
class methods of the model, tried first). A non-hash `a` on a custom action → 400 (MDA-107).

**MDA-059 Which actions CanCan checks.** Given an ability with no rule on `Role`, when
`GET /api/v2/roles?do=x`, then `authorize! :index, Role` refuses first (403); `?do=` on show, update
and destroy authorizes the loaded record. Given the `/custom_action/` form, then no CanCan check at
all: e.g. with only `can :read, PushSubscriber, user_id:`, `GET
/api/v2/push_subscriber/custom_action/acknowledge?push_message_id=1` answers 200 with someone else's
message. Each action authorizes itself, or not (see the callers above).

**MDA-060 What an action receives.** Given an authenticated request, then `params` (all request
parameters, `request.parameters`) gain `current_user_id` (integer), `request_url`, `remote_ip`,
`request_verb` and `token` (the bearer token without `Bearer `, nil without one); client values under
these names are overwritten.

**MDA-061 Public actions.** Given `public_action :vapid_public_key`, when it is called with no token,
then it runs (200) with no `Token` header and no CanCan; with a token, it is still served.

**MDA-062 A public action trusts a client's `current_user_id`.** Given a public action, when the
request carries `current_user_id=999`, then the action receives `params[:current_user_id] == "999"`
(no authentication ran to overwrite it); `response_headers` sent by the client are dropped.

**MDA-063 Unknown action.** Given `GET /api/v2/test_api/custom_action/nope`, then `NoMethodError`:
production 500 `{"error":"NoMethodError"}`.

**MDA-064 Any public instance method is an action.** Given an `Endpoints::<Model>` class, then the
action name is checked against all its public instance methods, `Object`'s and Active Support's
included: `custom_action/validate_request` → 200 `null`; `custom_action/to_json` → 200
`"{\"definition\":{}}"`; `POST custom_action/result=` → 200 echoing the params (including the
caller's own token); `custom_action/instance_variables` → `ArgumentError`, 500.

**MDA-065 Response headers from an endpoint.** Given an action that sets
`params[:response_headers] = {"Token" => t, "X-Other" => "v"}`, then the response carries `Token: t`
only; a client-sent `response_headers` is dropped before any custom action runs.

**MDA-066 Subject actions.** Given `Api::SubjectSession.finder` set and `subject_action :packages`,
when called with a valid subject token (`Authorization: Bearer <subject jwt>`), then the action runs
with `params[Api::SubjectSession.id_param]` = the token's subject id (a client value dropped), no
CanCan, and `Token` renewed with a new subject token; without a token, with an expired or forged one,
or with a User's JWT, then 401 `{"error":"Invalid or Expired token"}` and no renewal.

**MDA-067 Subject login actions and CORS.** Given `subject_login_action :verify_otp`, then it is public,
hands out the token only through `params[:response_headers]` (MDA-065), and every answer of a subject
or subject login action, refusals included, carries `Access-Control-Allow-Headers: Authorization,
Content-Type` (`cors_allow_headers`).

**MDA-068 Subject sessions off by default.** Given `Api::SubjectSession.finder` nil, then a subject
action always answers 401, and a subject token is never accepted anywhere.

**MDA-069 The subject token.** `Api::SubjectSession.issue(subject)` is an HS256 JWT `{sub: id, exp:}`
signed with `Rails.application.key_generator.generate_key(key_purpose, 32)` (default purpose
`"model_driven_api subject session token"`), expiring after `SESSION_TIMEOUT_IN_MINUTES` (31);
`subject(token)` is the finder's record for a valid token, nil for anything else (a User's JWT
included); a User's endpoint never accepts it. Changing `key_purpose` or `secret_key_base` ends every
subject session (no previous-key window).

**MDA-070 Info endpoints for subjects.** Given the default `info_actions` `["ntp"]`, when
`GET /api/v2|v3/info/ntp` carries a valid subject token, then 200 and `Token` renewed with a subject
token; any other info endpoint refuses it (MDA-071).

**MDA-071 A valid subject session on a closed path.** Given a valid subject token, when it is sent to a
path not open to subjects, then 403 where the path serves Users (a routed info endpoint, a
dispatchable custom action, a concrete model) and 404 where it serves nothing; the token is not
renewed. An expired or forged subject token still gets 401.

**MDA-072 Registries.** `public_action`, `subject_action` (also public) and `subject_login_action`
(also public) register per endpoint class name; `forget_subject_action :name` removes all three.
`Endpoints::<Classify(ctrl)>` is loaded (`safe_constantize`) before the checks, once per request;
it never falls back to a top-level constant.

**MDA-073 OpenAPI descriptions validate nothing.** `self.desc 'Model', :action, {...}` stores the
action's OpenAPI definition (used by `info/openapi`); `validate_request` does nothing, so every
request reaches the action whatever the definition says.

**MDA-074 The shipped sample endpoint.** In every host, `Endpoints::TestApi#test` answers any
authenticated user at `GET|POST /api/v2|v3/test_api/custom_action/test` with all its params echoed
(including the caller's bearer token in `params.token`); `GET /api/v2/test_apis` without `do`
(not a model) → `NoMethodError` (`undefined method 'accessible_by' for class TestApi`), 500.
`Api::ModelResolver` lets `TestApi` through as the only non-ActiveRecord class.
`EndpointValidationError`, raised by an action, answers 501 `{"error": <message>}` in production.

**Open questions**

1. MDA-059, the `/custom_action/` form skips CanCan entirely, and many host actions don't authorize
   themselves (mydeli_models `bulk_update_rows`, mytask `bulk_update_position`, depetro `bulk_upsert`,
   tracker `set_antenna_power`, …): any authenticated user (or m2m token) can run them. Options:
   (a) keep and ticket each host action; **(b) ★ recommended**: require `authorize! :<action_name>,
   @model` (or a default `:custom_action`/`:read` ability) before dispatching, with `public_action`
   and subject actions exempt, introduced behind a setting so hosts add the abilities first;
   (c) default-deny with a per-action opt-out declaration.
2. MDA-062, a public action receives a client-forged `current_user_id`, contrary to CLAUDE.md ("nil
   there"); no current public action reads it. Options: **(a) ★ recommended**: drop the client's
   `current_user_id` before every custom action (as the subject id is), so it is nil in public ones;
   (b) keep and fix the docs.
3. MDA-063, an unknown action answers 500. Options: **(a) ★ recommended**: 404 `{"error":"Not found"}`
   (the subject refusal logic already calls it "serves nothing"); (b) keep.
4. MDA-064, actions resolve against every public method, `Object`'s included. Options:
   **(a) ★ recommended**: only methods the endpoint class (or a module it includes, like zpl_management's)
   defines, not `NonCrudEndpoints`, `Object` or Active Support (`public_instance_methods` minus
   `NonCrudEndpoints.public_instance_methods`); (b) only actions declared with `desc`; (c) keep.
5. MDA-073, `validate_request` is a placeholder. Options: (a) implement validation against `desc`
   (400 on mismatch), risky for hosts whose definitions are approximate; **(b) ★ recommended**: drop
   the placeholder and say in the docs that `desc` is documentation only; (c) keep.
6. MDA-074, the sample `TestApi` ships in every host and echoes the caller's params. Options:
   **(a) ★ recommended**: move `Endpoints::TestApi`/`TestApi` into the Dummy app (and drop the
   resolver's `TestApi` exception); (b) keep.

## PushSubscriber endpoints

The Web Push custom actions of `Endpoints::PushSubscriber` (`app/models/endpoints/push_subscriber.rb`):
`vapid_public_key` (public), `subscribe`, `send_push` (single and bulk), `broadcast_push`,
`acknowledge`; private `send_push_single`, `send_push_bulk`, `broadcast_push_all`. They use
thecore_backend_commons' `PushSubscriber`, `PushMessage`, `PushDispatchJob` and
`ThecoreBackendCommons::PushNotificationService` (in the gemspec closure). JSON shapes come from
`ModelDrivenApiPushSubscriber`/`ModelDrivenApiPushMessage` ([Serialization](#serialization-options-and-hidden-secrets)).

Callers: IMAS host `config/initializers/push_subscriber_concern.rb` (adds the public
`server_time_zone`); MyTask maintenance `src/hooks/push/usePushSubscription.jsx:39,57` (VAPID key,
subscribe) and `src/hooks/communications/useSendMessage.jsx:42`; MyTask planner
`src/hooks/push/usePushNotifications.jsx:86,112`.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-075 | host contract | proposed | existing, not id-named: `test/requests/api/v2/push_subscriber_test.rb` |
| MDA-076 | host contract | proposed | existing, not id-named: `test/requests/api/v2/push_subscriber_test.rb` |
| MDA-077 | security | proposed | existing, not id-named: `test/requests/api/v2/push_subscriber_test.rb` |
| MDA-078 | security | proposed | existing, not id-named: `test/requests/api/v2/push_subscriber_test.rb` |
| MDA-079 | security | proposed | existing, not id-named: `test/requests/api/v2/push_subscriber_test.rb` |
| MDA-080 | security | proposed | existing, not id-named: `test/requests/api/v2/push_subscriber_test.rb` |
| MDA-081 | security | proposed | |

**MDA-075 VAPID public key.** Given the setting `vapid.public_key`, when `GET
/api/v2|v3/push_subscriber/custom_action/vapid_public_key` with or without a token, then 200
`{"vapid_public_key": <raw>}` (`null` when unset).

**MDA-076 Subscribe.** Given an authenticated user (no CanCan rule needed), when `POST
.../subscribe` with `endpoint`, `p256dh`, `auth`, `user_agent`, then `PushSubscriber.subscribe_for`:
201 for a new endpoint, 200 when the endpoint exists (keys updated, `expired_at` reset), body the
subscriber with `p256dh`, `auth` and `user: {id, email}`; no `endpoint` → 422
`{"error":"Validation failed: Endpoint can't be blank"}`.

**MDA-077 Send to one subscriber.** Given any authenticated user and any active subscriber (another
user's included), when `POST .../send_push` with `push_subscriber_id`, `title`, `body`
(optional `url`, `icon`), then the message is saved and dispatched synchronously, 201 with the message
(`sender_user_id: null`); unknown or expired subscriber → 404 `{"error":"Subscriber not found"}`;
missing `title` or `body` → 422 `{"error":"title is required"}` / `{"error":"body is required"}`.

**MDA-078 Send to many.** Given `push_subscriber_ids: [2, 9999]`, then one message per active
subscriber through `insert_all` (no validations, no callbacks), one `PushDispatchJob` each, 201
`{"created":[...],"failed":[9999]}`; `sender_user_id` is the client's `sender_user_id` parameter
(any user id).

**MDA-079 Broadcast.** Given any authenticated user, when `POST .../broadcast_push` with `title` and
`body` (optional `url`, `icon`, `message_type`, default `"communication"`), then one message per
subscriber with `expired_at IS NULL`, `sender_user_id` the caller, one job each, 201
`{"enqueued":N}` (`{"enqueued":0}` with none).

**MDA-080 Acknowledge.** Given any authenticated user and any message id, when `POST
.../acknowledge` with `push_message_id` and `received`/`read` truthy, then `received_at`/`read_at` is
set once (never overwritten) and 200 with the whole message (title and body included); unknown id →
404 `{"error":"Message not found"}`.

**MDA-081 Errors inside send and broadcast.** Given an unexpected error in `send_push` or
`broadcast_push`, then 500 `{"error": <the exception's message>}` in every environment.

**Open questions**

1. MDA-077, MDA-079, any authenticated user can push to any user's devices and broadcast to everyone.
   Options: (a) keep (MyTask lets every user message colleagues); **(b) ★ recommended**: check abilities:
   `send_push` and `broadcast_push` need `can :create, PushMessage` (broadcast a dedicated
   `:broadcast_push` ability), so the host decides who may push; (c) only admins.
2. MDA-078, the bulk sender is whatever the client says. Options: **(a) ★ recommended**: the caller
   (`current_user_id`), as broadcast does, and set it on the single send too; (b) keep.
3. MDA-080, anyone can read and mark any message. Options: **(a) ★ recommended**: only the
   recipient (the message's subscriber's user) may acknowledge, 404 otherwise; (b) keep.
4. MDA-081, the exception's message goes to the client. Options: **(a) ★ recommended**: log it with the
   request id, answer 500 `{"error":"Push could not be sent"}`; (b) keep.

## raw/sql

The SQL escape hatch: `POST|GET /api/v2/raw/sql` (`app/controllers/api/v2/raw_controller.rb`) and
`/api/v3/raw/sql` (`app/controllers/api/v3/raw_controller.rb`, ADR 0004), `SafeSqlExecutor`
(`lib/safe_sql_executor.rb`, host ADR 0048), the `thecore_raw` role `RawSqlGrants`
(`lib/raw_sql_grants.rb`), the rake tasks `thecore:db:raw_grants` and its seed hook
(`lib/tasks/model_driven_api_tasks.rake`), the migration `20261125120000_apply_thecore_raw_grants.rb`,
the boot report (engine `after_initialize`, only under `Rails::Server`) and `GET
/api/v2|v3/info/raw_sql`. Internal: `setting`, `validate!`, `run`, `translate`,
`release_advisory_locks`, `check_result_size!`, `legacy_execute`, `log_unenforced`,
`ensure_role`, `grant_tables`, `columns_by_relation`, `revoke_functions`, `superuser?`.

Callers: MyDeli FE `src/store/thecore/tables.js:90,103` and MyWarehouse FE `tables.js:109,140` (v2,
`json_agg(...) AS result`); contract tests in mydeli-default and mydeli-luxottica
`test/integration/raw_sql_test.rb` and mywarehouse-imas `test/integration/raw_sql_test.rb` (v2 and
v3); mywarehouse-depetro `bin/labs-sql` and `test/rest/*.http`. `IntegrationLog` exists only in the
IMAS host (`app/models/integration_log.rb`: `severity`, `description`, `data` jsonb). No deploy sets
`RAW_SQL_ENFORCE=false`; nothing calls `thecore:db:raw_grants` but the seed hook and the migration.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-082 | security | proposed | existing, not id-named: `test/requests/api/raw_sql_grants_test.rb` |
| MDA-083 | host contract | proposed | existing, not id-named: `test/requests/api/raw_sql_test.rb` |
| MDA-084 | host contract | proposed | existing, not id-named: `test/requests/api/raw_sql_test.rb` |
| MDA-085 | security | proposed | existing, not id-named: `test/requests/api/raw_sql_test.rb` |
| MDA-086 | security | proposed | existing, not id-named: `test/requests/api/raw_sql_test.rb` |
| MDA-087 | security | proposed | existing, not id-named: `test/requests/api/raw_sql_test.rb` |
| MDA-088 | security | proposed | existing, not id-named: `test/requests/api/raw_sql_grants_test.rb`, `test/lib/raw_sql_grants_test.rb` |
| MDA-089 | security | proposed | |
| MDA-090 | security | proposed | existing, not id-named: `test/requests/api/raw_sql_test.rb` |
| MDA-091 | host contract | proposed | existing, not id-named: `test/requests/api/raw_sql_test.rb` |
| MDA-092 | other | proposed | existing, not id-named: `test/requests/api/raw_sql_test.rb` |
| MDA-093 | security | proposed | existing, not id-named: `test/lib/raw_sql_grants_test.rb` |
| MDA-094 | host contract | proposed | existing, not id-named: `test/lib/raw_sql_grants_test.rb` |
| MDA-095 | security | proposed | existing, not id-named: `test/requests/api/raw_sql_grants_test.rb`, `test/lib/raw_sql_grants_test.rb` |

**MDA-082 Who may call it.** Any authenticated User (no CanCan rule); no token → 401 (MDA-009).
`GET` with `?query=` and `POST` with `query` in the body are the same.

**MDA-083 v2 answer.** Given `query = "SELECT json_agg(email) AS result FROM users"`, then 200 with the
value of `result` of the first row (`["user1@example.com"]`); no `query` → 400
`{"error":"Query is required"}`; no `result` column (`SELECT 1 AS x`) or no row
(`SELECT 1 AS result WHERE false`) → 400 `{"error":"Query must return a key called result"}`.

**MDA-084 v3 answer.** Given a valid SELECT, then 200 with the rows as a plain JSON array
(`[{"x":"off"}]`), never a JSON:API envelope; no `query` → 400 `{"error":"Query is required"}`.

**MDA-085 Rejected queries.** Given several statements, a data-modifying statement anywhere (CTEs
included), `SELECT INTO`, `FOR UPDATE/SHARE`, a call to one of `DENIED_FUNCTIONS` (`set_config`,
advisory locks, large-object writers, `pg_terminate_backend`, `pg_cancel_backend`, `pg_sleep*`,
`pg_notify`, with or without schema), `EXPLAIN`, a syntax error (`SELEC 1`), or a query over
`RAW_SQL_MAX_QUERY_BYTES` (100 KB), then v3 422 / v2 400
`{"error":"raw_sql_rejected","reason":"only_single_select"|"data_modifying_statement"|"locking_clause"|"function_not_allowed"|"syntax_error"|"query_too_large"}`
and nothing is written.

**MDA-086 Failed queries.** Given an allowed query that fails, then `raw_sql_failed`:
`SELECT 1/0` → `{"error":"raw_sql_failed","reason":"query_error","sqlstate":"22012"}` (v3 422, v2 400);
over `RAW_SQL_STATEMENT_TIMEOUT` (15s) or `lock_timeout` (1s) → `timeout`; a result over
`RAW_SQL_MAX_RESULT_BYTES` (10 MB) → `result_too_large`, v3 413; called inside an open transaction →
`nested_transaction`. PostgreSQL's message never reaches the client; it is logged with the request
id.

**MDA-087 How it runs.** Its own transaction, `READ ONLY` (a write hidden from the parser →
`not_permitted`), `SET LOCAL statement_timeout`, `lock_timeout`, `work_mem` (16MB) and, only when the
app is superuser, `temp_file_limit` (256MB); `select_all`, always rolled back;
`pg_advisory_unlock_all()` afterwards.

**MDA-088 Full protection (`thecore_raw`).** Given the grants applied and the app superuser, then the
query runs as `thecore_raw`: a secret-named column (`SELECT encrypted_password FROM users`), the same
through a string (`query_to_xml('select encrypted_password from users', ...)`), an excluded table
(`SELECT * FROM used_tokens`), `pg_read_file('/etc/hostname')` and `pg_authid` all answer
`{"error":"raw_sql_rejected","reason":"not_permitted"}`; non-secret columns are served.

**MDA-089 Reduced protection.** Given the role missing, not usable, or with `set_config` still
executable (`RawSqlGrants.reasons` not empty, e.g. `["set_config_executable"]` on a database where the
grants never ran), then the query runs as the app's own (superuser) role, with the parser, `READ
ONLY` and limits only: `SELECT encrypted_password FROM users` → 200 with the bcrypt hash,
`SELECT pg_read_file('/etc/hostname')` → 200 with the server's file, `SELECT count(*) FROM pg_authid`
→ 200.

**MDA-090 `RAW_SQL_ENFORCE=false`.** Given the variable `"false"` (case and spaces ignored: `" FALSE "`
too; `"0"` does not), when a query is *rejected* (parser, size, `not_permitted`), then it is logged
and run again the old way (regex `^(WITH .+)?SELECT `, `connection.execute`, as the app's role, no
limits): `SELECT encrypted_password FROM users` → 200 with the hash even under full protection;
`SELECT 1 AS x; SELECT 2 AS y` → 200 `[{"y":2}]`. A *failed* query (timeout, error, oversize) is never
rerun. The legacy path's errors answer v3 400 `{"error": <PostgreSQL's message>}`, v2 400 as MDA-083.

**MDA-091 The IntegrationLog host contract.** Given `RAW_SQL_ENFORCE=false` and a host defining
`::IntegrationLog`, then a rerun writes `IntegrationLog.create!(severity: "warning", description:
"raw/sql: raw_sql_rejected (<reason>), run anyway because RAW_SQL_ENFORCE=false", data:
{correlation_id:, reason:, query: <first 10,000 chars>})`; without the constant nothing is written and
nothing raises; a failing `create!` is logged, never raised.

**MDA-092 Byte caps from the environment.** Given `RAW_SQL_MAX_QUERY_BYTES` or
`RAW_SQL_MAX_RESULT_BYTES` not an integer, then the default is used with a warning; the GUC settings
(`RAW_SQL_STATEMENT_TIMEOUT`, `_LOCK_TIMEOUT`, `_WORK_MEM`, `_TEMP_FILE_LIMIT`) pass through, a bad
one is PostgreSQL's to refuse (`query_error`).

**MDA-093 The grants.** `RawSqlGrants.apply!` (superuser only, one transaction, idempotent) makes
`thecore_raw` `NOLOGIN NOINHERIT` without superuser/createrole/bypassrls; `REVOKE ALL` then `SELECT`
on every table, partitioned and foreign table in the current schema except `ldap_servers`,
`thecore_settings`, `used_tokens`, `push_subscribers`, `action_mailbox_inbound_emails`,
`integration_logs`; a per-column grant leaving out names matching
`passw|secret|token|_key|crypt|salt|certificate|otp|ssn|cvv|cvc`; only `security_invoker` views;
default privileges for new tables; `EXECUTE` on every `pg_catalog` overload of `DENIED_FUNCTIONS`
revoked from `PUBLIC` and the role. Not superuser → nothing changed, a warning, `:skipped`.

**MDA-094 When the grants run.** The migration `ApplyThecoreRawGrants` the first time; then
`rails thecore:db:raw_grants` at the end of every `thecore:db:seed` (prints `thecore_raw grants
applied` or `... skipped: the database user is not superuser`), whatever order the engines load in.

**MDA-095 Reporting the protection.** `GET /api/v2|v3/info/raw_sql` (authenticated) → 200
`{"protection":"full"|"reduced","reasons":[...],"enforce":true|false}`; at `rails server` boot a
warning when reduced (never an exception, also when the database can't be asked).

**Open questions**

1. MDA-089, with reduced protection (a database where the grants never ran, or a non-superuser app
   connection) any authenticated user reads every secret and the server's files. Options:
   (a) keep (warned at boot and in `info/raw_sql`); **(b) ★ recommended**: refuse every raw/sql query
   with `{"error":"raw_sql_rejected","reason":"protection_reduced"}` unless an explicit opt-in
   (`RAW_SQL_ALLOW_REDUCED=true`) is set, so a forgotten grant fails closed; (c) add `pg_read_file`,
   `pg_ls_dir`, `pg_read_binary_file`, `lo_get` and `dblink*` to `DENIED_FUNCTIONS` and keep running.
2. MDA-090, `RAW_SQL_ENFORCE=false` also reruns `not_permitted` queries, so it reopens every secret
   the role hides. Options: **(a) ★ recommended**: never rerun `not_permitted` (only parser and size
   rejections), and rerun under `thecore_raw` when protected; (b) drop the switch (no deploy uses it,
   the rollout is over); (c) keep.
3. MDA-090, the legacy path answers v3 with PostgreSQL's message. Options: **(a) ★ recommended**:
   the same `{error, reason, sqlstate}` body as the enforced path; (b) keep (opt-in fallback).
4. `SafeSqlExecutor.translate` uses `PG::Result::PG_DIAG_SQLSTATE` with no guard, but `pg` is only in the
   Gemfile, not the gemspec. Options: **(a) ★ recommended**: declare `pg` in the gemspec (the gem
   is PostgreSQL-only: `pg_query`, the role, `pg_advisory_unlock_all`); (b) read the SQLSTATE through
   `error.cause.respond_to?(:result)` only and keep `pg` out.

## info and OpenAPI

`Api::V2::InfoController` (`version`, `roles`, `heartbeat`, `ntp`, `raw_sql` (in
[raw/sql](#rawsql)), `translations`, `schema`, `dsl`, `settings`, `openapi` alias `swagger`),
`Api::V3::InfoController` (`openapi`/`swagger` only), `ModelDrivenApi.app_version`, `Api::OpenApi::Base`,
`::V2`, `::V3` (`lib/api/open_api/`). `version`, `swagger`, `openapi` skip authentication; the others
authenticate as any request (subjects only on `ntp`, MDA-070).

Callers: no frontend reads `info/openapi`; thecore_ui_commons' own `/info/swagger` page redirects to
it (UIC-005); `info/version` is read by support and the Labs version checks (`GET
/api/v2/info/version` on each host); `info/settings` by frontends for public values
(`vapid.public_key`); `info/ntp` by MyReservation employees (subject sessions).

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-096 | host contract | proposed | existing, not id-named: `test/requests/api/v3/info_test.rb` |
| MDA-097 | security | proposed | existing, not id-named: `test/requests/api/v3/info_test.rb` |
| MDA-098 | security | proposed | existing, not id-named: `test/requests/api/v3/info_test.rb` |
| MDA-099 | host contract | proposed | existing, not id-named: `test/requests/api/v3/info_test.rb` |
| MDA-100 | host contract | proposed | existing, not id-named: `test/requests/api/subject_session_refusals_test.rb` |
| MDA-101 | other | proposed | |
| MDA-102 | security | proposed | existing, not id-named: `test/initializers/default_json_attrs_test.rb` |
| MDA-103 | security | proposed | existing, not id-named: `test/initializers/default_json_attrs_test.rb` |
| MDA-104 | security | proposed | existing, not id-named: `test/requests/api/info_settings_test.rb` |

**MDA-096 Version.** Given a `version` file in `Rails.root` containing `"3.23.95\n"`, when `GET
/api/v2|v3/info/version` without a token, then 200 `{"version":"3.23.95"}`; without the file,
`{"version":null}`.

**MDA-097 OpenAPI without authentication.** Given no token, when `GET /api/v2/info/openapi` (or
`swagger`, or v3), then 200 with an OpenAPI 3.0.0 document: `info.title` `"<main.app_name> API"`
(`" API"` when unset), `servers[0].url` `<scheme>://<host>:<port>/api/v2` (v3: `/api/v3`), bearer
security, and paths for every `ApplicationRecord` subclass (columns and types, CRUD, search, custom
actions from `Endpoints::<Model>.instance_methods(false)` and their `desc`), `/authenticate`,
`/raw/sql`, `/info/*`. Generating it instantiates every model (`Model.new`).

**MDA-098 Roles.** Given any authenticated user, when `GET /api/v2|v3/info/roles`, then 200 with every
Role (`Role.all.to_json`, all columns), no CanCan check.

**MDA-099 Heartbeat.** Given an authenticated user, then 200 with `current_user.to_json` (the model's
default serializable hash: `id, email, created_at, updated_at, admin, lock_version, locked, …`, no
`encrypted_password`), and a renewed `Token`; 401 without a token.

**MDA-100 Server clock.** Given an authenticated user or subject, then 200
`{"server_time_utc":"2026-12-13T10:26:10.224Z"}`.

**MDA-101 Translations.** Given `GET /api/v2/info/translations`, then 200 with the whole I18n tree of
`locale` (default `it`, e.g. `{"ransack":{"search":"cerca",...}}`); `locale=en` the English tree;
an unavailable locale (`xx`) → `I18n::InvalidLocale`, 500.

**MDA-102 Schema.** Given an authenticated user, then 200 with, for each `ApplicationRecord` subclass
the user `can? :read` (class level), its column names and types except `*_id`, its `has_many`,
`has_one`, `belongs_to` associations to ApplicationRecord models, and its `json_attrs[:methods]`;
column names include secret-named ones (`ldap_servers.admin_password`, `used_tokens.token`), never
values. With only `can :read, PushSubscriber, user_id:`, only `push_subscribers` is listed.

**MDA-103 DSL.** Given an authenticated user, then each readable model's resolved `json_attrs`
(`{"except":[],"methods":["assets_paths","rich_content_html"]}` for a default-only model).

**MDA-104 Settings.** Given an authenticated user, then 200 `{ns => {key => raw}}` for every
`ThecoreSettings::Setting`, a Secret setting's value `null`.

**Open questions**

1. MDA-097, the OpenAPI document (every table, column, custom action of the installation) is public.
   Options: (a) keep (the frontends' developers read it without logging in); **(b) ★ recommended**:
   require a token like the other info endpoints (no frontend reads it; thecore_ui_commons' page runs
   signed in), keep `version` public; (c) public only in non-production environments.
2. MDA-101, an unknown locale answers 500. Options: **(a) ★ recommended**: fall back to the default
   locale (`it`); (b) 400; (c) keep.
3. MDA-098, any authenticated user lists every role. Options: **(a) ★ recommended**: keep (frontends
   build role pickers from it; role names are not secret); (b) require `can :read, Role`.

## Serialization options and hidden secrets

What a record looks like in JSON and what a client may ask for: `Api::V2::RequestJsonAttrs`
(`lib/api/v2/request_json_attrs.rb`, ADR 0006, prepended by `config/initializers/request_json_attrs.rb`),
`json_attrs` resolution and `reject_non_hash_json_attrs` (v2 controller), `Api::HiddenSecrets`
(`lib/api/hidden_secrets.rb`), `Api::ResourceAttributeSet` (`lib/api/resource_attribute_set.rb`),
`Api::V3::SerializerFactory` (`lib/api/v3/serializer_factory.rb`, ADRs 0001-0002), `AutoIncludeJson`
(`config/initializers/auto_include_json.rb`), the model concerns `ModelDrivenApiApplicationRecord`
(`ransackable_attributes`, `ransackable_associations`), `ModelDrivenApiDefaultJsonAttrs`,
`ModelDrivenApiUser`, `ModelDrivenApiRole`, `ModelDrivenApiPushSubscriber`, `ModelDrivenApiPushMessage`
(`lib/concerns/`), `ModelDrivenApi.smart_merge`, `ModelDrivenApi::Current.dropped_json_attrs`.
Internal: `mark`, `normalize_includes`, `classify`, `reader?`, `our_code?`, `thecore_gem?`,
`gem_dirs`, `preloads`, `build_includes`, `sanitize_includes`, `parsed_includes`, `extract_includes`.

Callers: about 100 `json_attrs` declarations through `ModelDrivenApi.smart_merge` in the host ATOMs
(mytask, mydeli_models, mywarehouse, tracker, spot ATOMs, print, zpl, connector-bancolini-dynamicsnav);
thecore_backend_commons adds `methods: [:assets_paths, :rich_content_html]` to every model and
`TimeZoneAware` `*_server_tz`/`*_record_tz`; thecore-spot-overrides' User
`except: [:encrypted_access_token, :access_token, :access_token_digest]`; thecore_auth_commons'
`LdapServer` (`write_only_attributes`, its own `ransackable_attributes`); mywarehouse `Plant`
`include: [:users]` with no `only:`; the IMAS host's `test/integration/hidden_secrets_test.rb` and
`json_attrs_*_test.rb`; every frontend reading fields through `a[...]`.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-105 | host contract | proposed | existing, not id-named: `test/initializers/default_json_attrs_test.rb` |
| MDA-106 | host contract | proposed | |
| MDA-107 | host contract | proposed | existing, not id-named: `test/requests/api/v2/json_attrs_param_test.rb` |
| MDA-108 | security | proposed | existing, not id-named: `test/lib/api/hidden_secrets_test.rb` |
| MDA-109 | security | proposed | existing, not id-named: `test/lib/api/v2/request_json_attrs_test.rb`, `test/requests/api/hidden_secrets_test.rb` |
| MDA-110 | security | proposed | existing, not id-named: `test/lib/api/v2/request_json_attrs_test.rb`, `test/requests/api/v2/request_json_attrs_test.rb` |
| MDA-111 | security | proposed | existing, not id-named: `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-112 | security | proposed | existing, not id-named: `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-113 | security | proposed | existing, not id-named: `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-114 | other | proposed | existing, not id-named: `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-115 | security | proposed | existing, not id-named: `test/lib/api/v2/request_json_attrs_test.rb`, `test/requests/api/v2/request_json_attrs_test.rb` |
| MDA-116 | security | proposed | |
| MDA-117 | security | proposed | |
| MDA-118 | security | proposed | |
| MDA-119 | security | proposed | existing, not id-named: `test/lib/api/hidden_secrets_test.rb`, `test/requests/api/hidden_secrets_test.rb` |
| MDA-120 | security | proposed | |
| MDA-121 | other | proposed | existing, not id-named: `test/lib/api/v3/serializer_factory_test.rb` |
| MDA-122 | other | proposed | existing, not id-named: `test/lib/api/v3/serializer_factory_test.rb` |
| MDA-123 | security | proposed | existing, not id-named: `test/lib/write_only_attributes_test.rb`, `test/requests/api/hidden_secrets_test.rb` |
| MDA-124 | other | proposed | existing, not id-named: `test/initializers/auto_include_json_test.rb` |
| MDA-125 | other | proposed | |

**MDA-105 Default shape.** Given an `ApplicationRecord` subclass with no concern (e.g. `RoleUser`), then
`json_attrs == {except: []}` as its own class method (every column, no methods, no includes; then
thecore_backend_commons' methods); abstract classes get none; an explicit concern included later
overrides or merges on top.

**MDA-106 The gem's own model shapes.** `User`: `except: [:lock_version, :updated_at]`,
`include: [:roles]`, `has_many :used_tokens, dependent: :destroy`; `Role`:
`except: [:lock_version, :created_at, :updated_at]`, `include: [users: {only: [:id]}]`;
`PushSubscriber`: `include: {user: {only: [:id, :email, :name, :surname]}}`; `PushMessage`:
`include: {sender: {only: [:id, :email, :name, :surname]}}` (merged with `smart_merge`, arrays
extended).

**MDA-107 Which options apply (v2).** `a` (or `json_attrs`, which wins) from the request, else the
action's `@json_attrs`, else the model's `json_attrs`, else `{}`. `a=id` or `a[]=id` (not a hash) →
400 `{"error":"The a parameter must be a hash, e.g. a[only][]=id"}` on index, show, create,
update/patch and every custom action (v2 and v3), before anything is saved; a plain destroy ignores
it.

**MDA-108 Hidden secrets.** `Api::HiddenSecrets.for(model)` is the model's columns whose name matches
`passw secret token _key crypt salt certificate otp ssn cvv cvc` or the host's `filter_parameters`
**and** that the model already hides (left out of `Model.new.serializable_hash`, in
`json_attrs[:except]`), plus every `write_only_attributes` name: for the Dummy `User`
`["encrypted_password", "reset_password_token", ...]`, not `sign_in_count`. Memoized per class. A
model whose `new` raises gets only its `except` and write-only names (warning logged).

**MDA-109 `a[only]` never returns a secret.** Given `a[only][]=encrypted_password&a[only][]=sign_in_count`
on `/api/v2/users`, then `[{"sign_in_count":0}]`: secrets are removed from `only` and added to
`except`; non-secret columns the model hides (Devise tracking) are served when asked.

**MDA-110 `a[methods]` rules.** A name the model declares in `json_attrs[:methods]` runs as before; a
column, association or `<assoc>_ids` is a plain read; any other name must be public, not a Symbol
callback in any `__callbacks` chain, not ending in `!`/`=`, with no required argument, and defined in
the host or a thecore gem (owning gem first, then `Rails.root` outside the gem paths); it runs under
`while_preventing_writes`, and if it writes or raises the record's attributes are restored and only
that field is dropped. `a[methods][]=destroy` → the field is absent and the record still exists.

**MDA-111 Dropped names.** Each dropped name is logged once per request
(`[model_driven_api] a/json_attrs: Role#destroy dropped (<reason>)`); the response stays 200.

**MDA-112 `a[include]`.** Only real associations are kept (`a[include][]=bogus` dropped), in hash,
array or string form; each included record is serialized with its own class's rules
(polymorphic ones too); preloading follows only real, non-polymorphic associations.

**MDA-113 ActiveModel objects.** The same rules apply to the ActiveModel objects a custom action
returns and serializes with the request's `a`.

**MDA-114 Options from the code are untouched.** A model's `json_attrs` or an action's `@json_attrs`
(not marked) serialize exactly as Rails would.

**MDA-115 Callbacks are never methods.** A public callback of ours (`before_validation
:set_site_from_project`) named in `a[methods]` is dropped (`a callback`), unless the model declares
it in `json_attrs[:methods]`; also on included and polymorphic records.

**MDA-116 A secret-named column the model doesn't hide is served.** Given `ALLOW_MULTISESSIONS="false"`
and `UsedToken` rows, when an authorized user asks `GET /api/v2/users?a[include][]=used_tokens&a[only][]=id`,
then every user's tokens come back (`{"id":1,"used_tokens":[{"token":"eyJhbGciOiJIUzI1NiJ9...","is_valid":true,...}]}`),
live JWTs of other users included; `GET /api/v2/used_tokens` lists them to anyone the abilities let
read `UsedToken` (myiot grants `can :manage, UsedToken, user_id:`), and
`q[used_tokens_token_start]=eyJ` filters users by them (`{"count":4}`). `PushSubscriber`'s `auth` and
`p256dh` (Web Push subscription keys, names outside the secret list) are served by every
PushSubscriber read and by `subscribe`.

**MDA-117 Ransack through an association to a model outside ApplicationRecord.** Given
`q[rich_text_rich_content_body_cont]=a` on `/api/v2/roles` (ActionText, or Active Storage
attachments), then Ransack raises (`Ransack needs ActionText::RichText attributes explicitly
allowlisted as searchable...`): 500 with that message in production.

**MDA-118 Ransackable lists.** `ransackable_attributes` = columns + ransackers − hidden secrets;
`ransackable_associations` = every association + ransackers. A model overriding
`ransackable_attributes` (LdapServer) must leave the secrets out itself; v3 `filter` checks the same
list, v3 `sort` `ransortable_attributes` ∩ columns.

**MDA-119 Hidden secrets are not ransackable.** `q[encrypted_password_start]`, `q[s]=encrypted_password
asc`, v3 `filter[encrypted_password]` and `sort=encrypted_password` are ignored; every other column
stays filterable; `write_only_attributes` are kept out even without the model's own override.

**MDA-120 `json_attrs` read errors.** Given a model whose `json_attrs` raises, then `{}` is used
silently (v2).

**MDA-121 v3 serializer per model.** `SerializerFactory.serializer_for(Role)` generates
`Api::V3::RoleSerializer` once (cached until restart; an explicit host class of that name wins),
`type` the plural model name, attributes from `ResourceAttributeSet` without `id`, one block
attribute per `json_attrs[:methods]` (called with `send`, private ones included), relationships for
`json_attrs[:include]` with their macro; nested serializers (`UserForRoleSerializer`) are flat, built
from the nested spec.

**MDA-122 `ResourceAttributeSet`.** `only` if given, else columns − `except`; minus hidden secrets;
`methods_list` and `includes` as declared; `parsed_includes` maps `:assoc` to `nil` and
`{assoc: spec}` to the spec.

**MDA-123 v3 never serializes a hidden secret.** Given a User, then no `encrypted_password` in v3
`attributes`, whatever `json_attrs` says; an `LdapServer` has no `admin_password`.

**MDA-124 Include preloading.** `to_json`/`as_json` with `include:` on a record or relation preloads the
named associations and serializes with a sanitized copy of the options; the caller's (possibly
frozen) hash is never mutated. Installed on every `ActiveRecord::Base` and `Relation` of the host.

**MDA-125 `ModelDrivenApi.smart_merge`.** Delegates to `ThecoreBackendCommons.smart_merge` (deep
merge, arrays extended).

**Open questions**

1. MDA-116, `used_tokens.token` (live JWTs) is readable through `a[include]`, Ransack and the CRUD
   endpoint, because `UsedToken` doesn't hide it; only installations with single session store tokens
   (none today), and myiot's ability exposes them by design. Options: **(a) ★ recommended**: treat
   every secret-named column as hidden for the API unless the model declares it readable
   (default-deny by name, as `RawSqlGrants` does), which also covers `UsedToken.token`; (b) declare
   `UsedToken.write_only_attributes = %i[token]` and exclude `UsedToken` from the catch-all routes;
   (c) keep.
2. MDA-116, `PushSubscriber#auth`/`p256dh` are served to anyone who can read push subscribers.
   Options: **(a) ★ recommended**: hide `auth` and `p256dh` (write-only: only the push service needs
   them); (b) keep.
3. MDA-117, `ransackable_associations` lists associations whose model Ransack refuses, so a filter
   through them answers 500 with Ransack's text. Options: **(a) ★ recommended**: list only
   associations to `ApplicationRecord` models (the others can't be searched anyway); (b) keep and turn
   the error into 400.
4. MDA-120, a failing `json_attrs` silently becomes "every column". Options: **(a) ★ recommended**:
   log the error (still `{}`); (b) let it raise; (c) keep.

## Error answers

`ApiExceptionManagement` (`lib/concerns/api_exception_management.rb`), included by every controller
of the gem (and so by mytask's Gantt controllers): the `rescue_from` map, registered **only when
`Rails.env.production?`**, and the helpers `api_error`, `unauthenticated!`, `unauthorized!`,
`not_found!`, `invalid!`, `not_unique!`, `stale!`, `endpoint_invalid!`, `fivehundred!`, which actions
also call directly in every environment. Callers: every frontend reads `{"error": ...}`; Bancolini's
test environment maps `AuthenticateUser::AccessDenied` to 401 itself (`config/environments/test.rb:86`).

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-126 | host contract | proposed | existing, not id-named: `test/lib/concerns/api_exception_management_test.rb` |
| MDA-127 | host contract | proposed | existing, not id-named: `test/lib/concerns/api_exception_management_test.rb` |
| MDA-128 | security | proposed | |
| MDA-129 | other | proposed | |

**MDA-126 Production only.** Given `RAILS_ENV` other than production, then no `rescue_from` is
registered: exceptions propagate (Rails' error page or the test's exception). In production the
`StandardError` catch-all is declared first, so the specific handlers win.

**MDA-127 The map.** In production: `CanCan::AccessDenied` → 403 `{"error":"You are not authorized
to access this page."}`; `AuthenticateUser::AccessDenied` → 401 `{"error":"AuthenticationError"}` with
`WWW-Authenticate: Token realm=Application`; `ActionController::RoutingError` and
`ActiveRecord::RecordNotFound` → 404 with the message; `RecordInvalid` and `RecordNotDestroyed` → 422
with `errors.full_messages.join(", ")`; `RecordNotUnique` → 422 `{"error":"A record with the same
unique values already exists"}` (database message only logged); `StaleObjectError` → 409 with the
message; `EndpointValidationError` → 501 with the message; `ForbiddenAttributesError` and anything
else (`NoMethodError` included, never mapped to 404) → 500.

**MDA-128 The 500 answer carries the exception's message.** Given an unexpected exception in
production, then 500 `{"error": exception.message}`: e.g. `ActiveRecord::InvalidForeignKey` →
`PG::ForeignKeyViolation: ERROR: update or delete on table "users" violates foreign key constraint
"fk_rails_d225876829" on table "role_users" DETAIL: Key (id)=(6) is still referenced from table
"role_users".`, `ActiveRecord::StatementInvalid` with the SQL, `undefined method 'keys' for nil`,
Ransack's allowlist text (MDA-117).

**MDA-129 `api_error` bodies.** `api_error(status:, errors:)` renders `{"error": <string>}`: an
`ActiveModel::Errors` as `full_messages.join(", ")`, an array joined with `", "`, anything else as
given; blank errors → `head status` with no body.

**Open questions**

1. MDA-128, production 500s send the exception's message, which can name tables, constraints, SQL and
   code. Options: **(a) ★ recommended**: answer 500 `{"error":"Internal server error","request_id":
   <id>}` and log the message with the request id (as raw/sql already does); map
   `InvalidForeignKey` to 422 `{"error":"The record is still referenced"}`; (b) only the
   database errors (`StatementInvalid` family) get a generic message; (c) keep.
2. MDA-126, the handlers exist only in production, so tests and development see different statuses
   from production (the suite checks handler selection, not answers). Options: **(a) ★ recommended**:
   register them in every environment except where `config.consider_all_requests_local` should show
   Rails' page (development), so tests assert real statuses; (b) keep.

## Boot-time invariants and host-wide configuration

What the engine imposes on every host at boot: `lib/model_driven_api.rb` (explicit requires,
`ModelDrivenApi.enforce_utc!`, `app_version`, `smart_merge`), `lib/model_driven_api/engine.rb`
(`register_json_api_mime_type`, `enforce_utc_time_zone`, `register_jwt_decoder` (its own seam),
`append_migrations`, the raw/sql boot report), `lib/model_driven_api/current.rb`, and the initializers
`after_initialize_for_model_driven_api.rb` (includes the concerns into `ApplicationRecord`, `User`,
`Role`, `PushSubscriber`, `PushMessage`), `default_json_attrs_registration.rb`, `request_json_attrs.rb`,
`auto_include_json.rb`, `cors_api_thecore.rb`, `wrap_parameters.rb`, `time_with_zone.rb` (comment
only). Callers: every host boots it; no host calls `enforce_utc!` or sets a non-UTC
`config.time_zone` (commented out everywhere; the deploy zone is the `main.time_zone` setting).

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-130 | host contract | proposed | existing, not id-named: `test/initializers/utc_time_zone_test.rb` |
| MDA-131 | host contract | proposed | existing, not id-named: `test/initializers/utc_time_zone_test.rb` |
| MDA-132 | host contract | proposed | |
| MDA-133 | host contract | proposed | |
| MDA-134 | security | proposed | |
| MDA-135 | host contract | proposed | |
| MDA-136 | host contract | proposed | existing, not id-named: `test/lib/self_contained_require_test.rb`, `test/gemspec_test.rb` |
| MDA-137 | host contract | proposed | |

**MDA-130 UTC only.** Given `config.time_zone` other than `UTC`/`Etc/UTC`, or
`config.active_record.default_timezone` other than unset/`:utc`, then boot fails with `ArgumentError`
(`model_driven_api requires config.time_zone to be UTC (got "Rome")...`).

**MDA-131 Datetimes in JSON.** A plain datetime renders as `...Z`; a value converted with
`in_time_zone(zone)` keeps its offset (no global `as_json` override).

**MDA-132 Migrations and MIME.** In a host (root ≠ the engine's), the gem's migrations are appended to
the host's (`used_tokens`, the raw grants); `application/vnd.api+json` is registered as `:json_api`
and parsed as JSON.

**MDA-133 Concerns at boot.** After initialization, `ApplicationRecord` gets the Ransack lists,
`User`/`Role`/`PushSubscriber`/`PushMessage` their concerns (MDA-106); every `ApplicationRecord`
subclass gets the default `json_attrs` as it is defined (`to_prepare`, before eager load).

**MDA-134 CORS for the whole host.** Every host request (not only `/api`) passes `Rack::Cors`
inserted first: any origin (`*`), every path, methods GET POST PUT PATCH DELETE OPTIONS HEAD, the
request headers `accept app authorization cache-control client-security-token content-type dnt
enc-data if-modified-since keep-alive lang origin session-id token user-agent user-data
x-requested-with`, exposed `authorization content-length token`, `max_age` 600, no credentials. Boot
prints `Loading CORS` to standard output.

**MDA-135 Global behaviour for the host's code.** `wrap_parameters format: [:json]` for every host
controller; `ActiveModel::Serialization#serializable_hash` prepended (MDA-113) and `AutoIncludeJson`
prepended to every `ActiveRecord::Base` and `Relation` (MDA-124), RailsAdmin and host code included.

**MDA-136 Self-contained require.** `require "model_driven_api"` in a fresh process defines `JSONAPI::Serializer`,
`Pagy`, `Kaminari`, `Ransack`, `SimpleCommand`, `JWT`, `ThecoreAuthCommons`, `PgQuery` and
`HttpAcceptLanguage`, without the host's Gemfile listing them.

**MDA-137 Per-request state.** `ModelDrivenApi::Current.dropped_json_attrs` is reset after every
request (Active Support CurrentAttributes).

**Open questions**

1. MDA-134, the engine opens CORS to any origin for every path of every host. Without credentials a
   browser can't use cookies, so the risk is low today, but the host can't narrow it without fighting
   the middleware. Options: (a) keep; **(b) ★ recommended**: keep the defaults but read the origins from
   a setting/env (`CORS_ORIGINS`, default `*`) and limit the resource to `/api/*` and `/cable`;
   (c) leave CORS to each host.
2. MDA-134, `puts "Loading CORS"` on every boot (also in rake tasks and tests). Options:
   **(a) ★ recommended**: drop it (or `Rails.logger.debug`); (b) keep.

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (model_driven_api#9, 2026-12-07) per thecore ADR 0014, re-checked in the full audit
draft (2026-12-13).

| guard | seam | kind | action |
| --- | --- | --- | --- |
| thecore_backend_commons' `ThecoreBackendCommons.jwt_decoder` (its old `defined?(::JsonWebToken)` probe) | WebSocket JWT decoder registration | B | this gem fills the extension point: `lib/model_driven_api/engine.rb` initializer `register_jwt_decoder` sets `JsonWebToken.decode` (3.21.1, released as a pair with thecore_backend_commons 3.17.0); tested in `test/channels/application_cable/connection_test.rb` |
| `lib/safe_sql_executor.rb:219` `defined?(::IntegrationLog)` | raw/sql | C | host contract: the host's `IntegrationLog` with `create!(severity:, description:, data:)` (MyTask IMAS' model, the only host defining it); stub in `test/dummy/app/models/integration_log.rb`, present and absent cases tested in `test/requests/api/raw_sql_test.rb` (MDA-091) |
| `app/controllers/api/v2/application_controller.rb:211` `"Authorize#{header}".constantize` for each `Settings.ns(:security).allowed_authorization_headers` | Authentication and JWT | C | host contract: each header named in the setting needs an `Authorize<Header>` command class (`.call(request)`, a SimpleCommand) provided by the host or a downstream ATOM (thecore-spot-overrides' `AuthorizeMachine2Machine`); the setting is empty by default (MDA-019). No Dummy stub yet: the present case is untested here |
| `respond_to?(:json_attrs)`, `respond_to?(:creation_key)`, `respond_to?(:write_only_attributes)` on the requested model | API v2 CRUD, Serialization options | C | host contract: the class-level DSL a host model may declare (`json_attrs`, `creation_key`; `write_only_attributes` from thecore_auth_commons); absent means the defaults |
| thecore_auth_commons' `LdapServer.ransackable_attributes` (`defined?(super)`, its Optional integration with Ransack) | Serialization options and hidden secrets | A | decided here: the rule already lives in this gem, which loads Ransack. `ModelDrivenApiApplicationRecord.ransackable_attributes` drops `Api::HiddenSecrets.for(model)`, which includes every `write_only_attributes` name, so `admin_password` is not ransackable without thecore_auth_commons' override (tested on a model declaring only `write_only_attributes`, `test/lib/api/hidden_secrets_test.rb`). thecore_auth_commons can delete its override in its next release with no pairing: it does not depend on this gem, and without Ransack nothing calls `ransackable_attributes` |
| `Api::SubjectSession.finder` nil check (`enabled?`, `lib/api/subject_session.rb:242`) | Custom actions and subject sessions | C | not a constant guard but a host-filled extension point (ADR 0007): mydeli-luxottica sets it; the Dummy app fills it with `test/support/subject_session_probe.rb`, and both set and unset cases are tested (MDA-066, MDA-068) |
| `config/initializers/knock.rb` (commented-out Knock setup) | none | D | deleted at the adoption: no host loads Knock |

Not integrations: `Api::ModelResolver`'s `safe_constantize` and `"Endpoints::#{name}".safe_constantize`
(`endpoint_model_name`, `CustomActionDispatcher.endpoint_action?`) resolve the model and endpoint
named by the request path (the gem's core job, any host class); `class_exists?` (`rescue NameError`) is
unused; `request.env["omniauth.auth"]` is filled by OmniAuth, a dependency of thecore_auth_commons
(in the closure); `Ldap::Authenticator`, `ThecoreAuthCommons.check_user`/`oauth_vars?`,
`PushDispatchJob`, `ThecoreBackendCommons::PushNotificationService`, `Settings`, `CanCan` are in the
closure (thecore_auth_commons, thecore_backend_commons, thecore_settings); `wrap_parameters`
`respond_to?`, `defined?(::Rails::Server)`, `klass.respond_to?(:__callbacks)` and
`app.config.respond_to?(:active_record)` are Rails framework probes.

Used with no guard and missing from the gemspec: `PG::Result::PG_DIAG_SQLSTATE`
(`lib/safe_sql_executor.rb:206`, the `pg` gem, only in the Gemfile): raw/sql open question 4.
