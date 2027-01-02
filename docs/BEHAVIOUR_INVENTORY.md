# Behaviour inventory: model_driven_api

- **ATOM**: model_driven_api, release line 3 (3.26.2)
- **Last full audit**: 2026-12-13 (confirmed by the maintainer, Phase B of gabrieletassoni/thecore#43)
- **Seams**: [Authentication and JWT](#authentication-and-jwt) · [WebSocket JWT decoder registration](#websocket-jwt-decoder-registration) · [API v2 CRUD and search](#api-v2-crud-and-search) · [API v3 JSON:API](#api-v3-jsonapi) · [Custom actions and subject sessions](#custom-actions-and-subject-sessions) · [PushSubscriber endpoints](#pushsubscriber-endpoints) · [raw/sql](#rawsql) · [info and OpenAPI](#info-and-openapi) · [Serialization options and hidden secrets](#serialization-options-and-hidden-secrets) · [Error answers](#error-answers) · [Boot-time invariants and host-wide configuration](#boot-time-invariants-and-host-wide-configuration)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `MDA-`). Inventory, tests and code change in the same commit.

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

Callers outside this gem (all eleven release/3 hosts resolve model_driven_api 3.24.1): the ACME
MyApp host (`backend`) and the hosts in `vendor/hosts` (myshop-default, myshop-globex,
mysensor-default, mylabel-default, myapp-default, myfleet-default, mystore-bancolini,
mystore-default, mystore-initech, mystore-acme), the ATOMs they bundle, and the frontends
on Bancolini's GitLab: MyShop FE (project 128), MyStore FE (203), MyApp planner (238), MyApp
maintenance (250), MyLabel (187), spot-auth (225). No frontend calls `/api/v3/` or `info/openapi`.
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
drawn only when `ThecoreAuthCommons.oauth_vars?`). Internal: `check_authorization`,
`authorization_commands`, `JsonWebToken.start_session`/`renew`/`session_minutes`. The failed-login limit on `/api/` is thecore_auth_commons' Rack
middleware, not this gem's. Subject sessions are in [Custom actions and subject sessions](#custom-actions-and-subject-sessions).

Callers: every frontend logs in with `POST /api/v2/authenticate` and reads the `Token` header
(MyShop FE `src/store/thecore/auth.js:9`, MyStore FE `src/store/thecore/tables.js:11`, MyApp
planner `src/contexts/data/DataContext.jsx:115`, MyApp maintenance
`src/contexts/communications/CommunicationsContext.jsx:162`, MyLabel `src/store/thecore/auth.js:10`,
spot-auth `public/config.json`); thecore-example-overrides seeds
`security.allowed_authorization_headers = "Machine2Machine"` (`db/seeds.rb:7`) and ships
`AuthorizeMachine2Machine` (`app/commands/authorize_machine_2_machine.rb`), the only pluggable
command; the hosts' `authentication_flows_test.rb` and ACME `test/integration/locked_user_test.rb`,
`machine_token_auth_test.rb`; mysensor's ability `can :manage, UsedToken, user_id: user.id`
(`config/initializers/abilities.rb:11`). Deploy configuration: `ALLOW_MULTISESSIONS` is `"true"` in
every compose file (spot-acme myapp and mystore, thecore_devcontainer, mystore-initech);
`SESSION_TIMEOUT_IN_MINUTES=120` on Labs myfleet and mystore-acme; `SECRET_KEY_BASE_PREVIOUS`
and its window come from thecore_devcontainer's `installation-secrets.sh`.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-001 | host contract | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-002 | host contract | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-003 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-004 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-005 | external integrations | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-006 | other | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-007 | host contract | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-008 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-009 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-010 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-011 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-012 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-013 | other | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-014 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-015 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-016 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-017 | data integrity | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-018 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-019 | host contract | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-020 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-021 | security | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-022 | other | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-023 | security | confirmed | `test/requests/api/oauth_routes_test.rb` |
| MDA-139 | host contract | confirmed | `test/requests/api/authentication_jwt_test.rb` |
| MDA-156 | security | confirmed | `test/requests/api/cookie_session_test.rb` |
| MDA-157 | security | confirmed | `test/requests/api/cookie_session_test.rb` |
| MDA-158 | security | confirmed | `test/requests/api/cookie_session_token_test.rb` |
| MDA-159 | security | confirmed | `test/requests/api/cookie_session_csrf_test.rb` |
| MDA-160 | security | confirmed | `test/requests/api/cookie_session_csrf_test.rb` |
| MDA-163 | host contract | confirmed | `test/requests/api/cookie_session_token_test.rb` |
| MDA-164 | host contract | confirmed | `test/requests/api/cookie_session_token_test.rb` |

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

**MDA-139 The login email is normalized.** Given a user `user1@example.com`, when `POST
/api/v2|v3/authenticate` with `auth[email]` `USER1@EXAMPLE.COM` or `"  user1@example.com  "` and the
right password, then 200 as MDA-001; a stored email with capitals is found by its lower-case form (the
same stripped, downcased email goes to LDAP). A wrong password is still 401, so only real failures
count for thecore_auth_commons' per-IP limit. Fixed in 3.26.0 ([#39](https://github.com/gabrieletassoni/model_driven_api/issues/39)): before it, the email was
looked up as sent, so capitals or spaces answered 401.

**MDA-006 A body without `auth`.** Given `POST /api/v2|v3/authenticate` whose body has no `auth` hash
(`email` at the top level, `auth=x`, or the Vue autologin's `{"atoken": ...}`), then 400
`{"error":"auth[email] and auth[password] are required"}` in every environment. Fixed in 3.25.0
([#15](https://github.com/gabrieletassoni/model_driven_api/issues/15)): before it, `NoMethodError`, a 500 with `undefined method '[]' for nil`.

**MDA-007 Sliding renewal.** Given any request authenticated as a User (JWT or a pluggable command),
when it passes authentication, then the response carries `Token` with a new JWT for that user
expiring `SESSION_TIMEOUT_IN_MINUTES` from now, and `params[:current_user_id]` is the user's id
(whatever the client sent under that name).

**MDA-008 Only `Bearer` carries a user's JWT.** Given a valid JWT, when it is sent as
`Authorization: Bearer <jwt>`, then it authenticates (200); as `Token <jwt>`, a bare `<jwt>`,
`bearer <jwt>`, with two spaces or a trailing word, then 401 `{"error":"Token Invalid or Expired
token"}` and no `Token` header. A token in a query parameter is never read as a JWT; in cookie mode the session cookie is (MDA-157). Machine tokens
read by an `Authorize<Header>` command (MDA-019, thecore-example-overrides' `AuthorizeMachine2Machine`)
are not affected. Fixed in 3.25.0 ([#16](https://github.com/gabrieletassoni/model_driven_api/issues/16), maintainer decision 2026-12-13 after the frontend
survey): before it, the last space-separated word of the header was the token, whatever came before.

**MDA-009 Refused tokens.** Given no `Authorization` header, then 401
`{"error":"Token Missing token, Token Invalid or Expired token"}` with
`WWW-Authenticate: Token realm=Application`; given a garbled token, an expired one, one signed with
another key, an `HS512` token signed with the right key, or an unsigned `alg: none` token, then 401
`{"error":"Token Invalid or Expired token"}`; no `Token` header in either case.

**MDA-010 A token without `exp`.** Given an HS256 token signed with the app's key carrying
`{user_id: 1}` and no `exp`, when it is sent, then 401 `{"error":"Token Invalid or Expired token"}`
(`exp` is a required claim). Fixed in 3.25.0 ([#15](https://github.com/gabrieletassoni/model_driven_api/issues/15)): before it, such a token never expired.

**MDA-011 The token of a deleted user.** Given a valid JWT whose `user_id` no longer exists, when it
is sent, then 401 `{"error":"Token Invalid or Expired token"}`, so the client logs in again. Fixed in
3.25.0 ([#15](https://github.com/gabrieletassoni/model_driven_api/issues/15)): before it, 404 `{"error":"Couldn't find User with 'id'=3"}`.

**MDA-012 A locked user's live token.** Given a JWT issued before the user was locked, when it is sent
after the lock, then 401 `{"error":"Token Invalid or Expired token"}` and no `Token` header; while
the user is unlocked the same token is served and renewed.

**MDA-013 Session length.** Given `SESSION_TIMEOUT_IN_MINUTES` unset, then tokens (User and subject
ones) expire after 31 minutes; given `"120"`, after 120; given a blank, non-integer or < 1 value
(`"abc"`, `"0"`, `" "`), then 31 and a warning naming `SESSION_TIMEOUT_IN_MINUTES` in the log. Fixed
in 3.25.0 ([#15](https://github.com/gabrieletassoni/model_driven_api/issues/15)): before it, `to_i` made such a value 0 and every token was issued already
expired.

**MDA-014 Signing key and algorithm.** Tokens are HS256, signed with
`Rails.application.credentials.secret_key_base`, else `ENV["SECRET_KEY_BASE"]`, else
`Rails.application.secret_key_base` (in development and test, the local key Rails generates); only
HS256 verifies (MDA-009). The last one since 3.29.1
([#52](https://github.com/gabrieletassoni/model_driven_api/issues/52)): before it, a login with
neither key set answered 500.

**MDA-015 Key rotation window.** Given `SECRET_KEY_BASE_PREVIOUS` and
`SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT` an ISO 8601 time in the future, when a token signed with the
previous key arrives, then it is accepted (200) and renewed with the current key; given a past,
missing or unparsable window end (`"garbage"`), then 401. Only a bad signature falls back: an
expired token stays expired.

**MDA-016 Single session (`ALLOW_MULTISESSIONS="false"`).** Given single session, then every encoded
token is stored in `used_tokens` (`is_valid: true`), a token absent from it or `is_valid: false` is
refused (401), and a login (password, LDAP or OAuth) retires every earlier token of that user before
issuing its own, which works on first use. A new token's row is saved once (one run of the model's
save callbacks; fixed in 3.25.1: 3.25.0 saved it twice, so a host broadcasting record changes
announced each token as a create and an update). Fixed in 3.25.0 ([#10](https://github.com/gabrieletassoni/model_driven_api/issues/10)): before it, the login
invalidated its own token too, so the JWT it returned answered 401 on first use.

**MDA-017 Single session: one live token per session.** Given single session, when an authenticated
request renews the token (MDA-007), then the new token is stored, the token just used becomes invalid,
and the user's invalid rows and rows older than a session are deleted: after a login and two renewals
`used_tokens` holds only the last token, valid. A client must send its requests with the latest
token (two requests in flight with the same token: the second gets 401). Fixed in 3.25.0
([#10](https://github.com/gabrieletassoni/model_driven_api/issues/10)): before it, every renewal added a row, nothing was pruned, and every renewed token
stayed valid until the next login.

**MDA-018 What turns single session on.** Only the exact string `"false"` does; unset, `"true"`,
`"FALSE"` or `"0"` mean multiple sessions, and then nothing is stored in `used_tokens`.

**MDA-019 Pluggable authorization headers.** Given
`Settings.ns(:security).allowed_authorization_headers = "Machine2Machine"`, when a request arrives,
then `AuthorizeMachine2Machine.call(request)` is asked first and its user, if any, is the caller
(renewal as MDA-007); otherwise the JWT. Each comma-separated name is stripped, blanks are skipped and
a name without an `Authorize<Name>` command is logged (`AuthorizeBogus`) and skipped; the setting
empty: JWT only. Tested with the Dummy app's `AuthorizeDummyMachine` (kind C stub). Fixed in 3.25.0
([#15](https://github.com/gabrieletassoni/model_driven_api/issues/15)): before it, a name with a space raised `NameError` on every request (500).

**MDA-020 OAuth callback.** Given `ThecoreAuthCommons.oauth_vars?`, when OmniAuth completes and calls
`GET|POST /auth/:provider/callback` (or `/api/v2/auth/:provider/callback`), then the identity comes
only from `request.env["omniauth.auth"]`: `check_user(email, first_name || name, last_name,
<provider>, uid: auth.uid)` with the web callback's provider names (`google_oauth2` → `google`), so
a user linked on the web is found by provider and uid; an active user gets 200 with the login's body
(`user.to_json(User.json_attrs)`, MDA-001) and a `Token` header; no user, a refused one or a locked
one gets 401 `{"error":"User not registered"}`. Without the env vars the routes don't exist. Fixed in
3.25.0 ([#13](https://github.com/gabrieletassoni/model_driven_api/issues/13)): before it, the match was by email only with the strategy's provider name, and
the body was Devise's default serializable hash.

**MDA-021 OAuth callback in single session.** Given `ALLOW_MULTISESSIONS="false"`, when the callback
succeeds, then it issues one token, stored valid, that works on the next request (200). Fixed in
3.25.0 ([#13](https://github.com/gabrieletassoni/model_driven_api/issues/13)): before it, a second `UsedToken.create!` hit the unique index: 422.

**MDA-022 OAuth failure and start.** `GET /api/v2/auth/failure` → 401
`{"error":"OAuth authentication failed"}`; `/auth/failure` redirects there; `GET /api/v2/auth/:provider`
redirects to `/auth/:provider` (OmniAuth).

**MDA-023 No token exchange.** `POST /api/v2|v3/auth/jwt` → 404 (removed in 3.15.0, private ticket 5860).

**MDA-156 Cookie mode: login.** Given `THECORE_SESSION_MODE=cookie` and `CORS_ORIGINS` listing
`https://app.example.com`, when `POST /api/v2|v3/authenticate` with that `Origin`, then 200, MDA-001's body,
no `Token` header, and the JWT in `Set-Cookie: __Host-thecore_session=...; path=/; secure; httponly;
samesite=strict` (no domain, no expiry). Without an `Origin`: the `Token` header and no cookie. With an
`Origin` not listed (`null` included): 403 `{"error":"Origin not allowed"}` before the credentials are
checked. Wrong credentials: MDA-003, no cookie.

**MDA-157 Cookie mode: the cookie is the session.** Given that cookie, when a request carries it, with or
without an `Origin`, then it authenticates as MDA-007 and the answer (a 404 too) sets the cookie with a new
JWT and no `Token` header. An expired, forged, empty or missing one, or that of a user locked or deleted
since, answers 401 and sets nothing. In single session (MDA-016, MDA-017) the cookie just used is retired,
and a new login retires the earlier ones.

**MDA-158 Cookie mode: Authorization wins.** Given both `Authorization` and the cookie, then only the first
is read: refused, the answer is 401. A browser (an `Origin`) authenticated by a Bearer token or by an
`Authorize<Header>` command (MDA-019) is served with neither a `Token` header nor a cookie, and its token is
not renewed, so in single session it stays valid. Without an `Origin`: `Token`, as MDA-007.

**MDA-159 Cookie mode: writes.** Given a request authenticated by the cookie with a method other than GET and
HEAD, then it needs an `Origin` in `CORS_ORIGINS` and `X-Thecore-CSRF: 1`; otherwise (no or unlisted origin, a
sibling subdomain's included; no or another header value) 403, nothing runs, and the session is neither renewed
nor retired. Reads, and writes with `Authorization`, need neither.

**MDA-160 Cookie mode: Custom Actions.** Given a Custom Action authenticated by the cookie, by path or `?do=`,
then with any method it needs `X-Thecore-CSRF: 1` (and a write its `Origin`, MDA-159), else 403 and it does not
run. A `Token` its endpoint sets in `params[:response_headers]` does not reach a browser's User session.

**MDA-163 Legacy mode.** Given `THECORE_SESSION_MODE` unset, blank or `legacy`, then the cookie is ignored (401
`Missing token`) and a browser's login answers the `Token` header, whatever its `Origin`, and no cookie.

**MDA-164 Cookie mode in OpenAPI.** The description of `GET /api/v2|v3/info/openapi` names the installation's
Session mode, `THECORE_SESSION_MODE`, `X-Thecore-CSRF: 1` and `CORS_ORIGINS`.


## WebSocket JWT decoder registration

`lib/model_driven_api/engine.rb` initializer `register_jwt_decoder` sets
`ThecoreBackendCommons.jwt_decoder = ->(token) { JsonWebToken.decode(token) }` (thecore ADR 0014
kind B, released as a pair with thecore_backend_commons 3.17.0). Caller:
thecore_backend_commons' `ApplicationCable::Connection` (`config/initializers/concern_cable_connection.rb:24-49`:
`?token=` or the `Authorization` header, m2m digest first, then the decoder, then `User.find_by`).
myshop-*, mysensor and mylabel hosts don't bundle thecore_backend_commons' cable connection. The Dummy
app's `app/channels/application_cable/` are real Action Cable classes.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-024 | host contract | confirmed | `test/channels/application_cable/connection_test.rb` |
| MDA-025 | security | confirmed | `test/channels/application_cable/connection_test.rb` |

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

Callers: every frontend's generic table store (MyShop FE and MyStore FE `src/store/thecore/tables.js`,
the MyApp planner and maintenance apps, MyLabel), always on v2. myapp's Gantt controllers
subclass `Api::V2::ApplicationController` (`app/controllers/api/v2/gantt/{gantt,task,link}_controller.rb`,
routes `api/v2/gantt`; task and link skip `extract_model`/`find_record` and scope with `accessible_by`).
`creation_key`: myapp `Report` (`subtask_code`) and `FreeReport` (`free_task_id`). Abilities with
conditions the per-record checks serve: mysensor (`can :manage, Thing, user_id:`), myapp
(`can :read, Todo, todo_assignees: { user_id: }`).

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-026 | security | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-027 | other | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-028 | security | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-029 | host contract | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-030 | host contract | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-031 | other | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-032 | host contract | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-033 | security | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-034 | data integrity | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-035 | security | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-036 | security | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-037 | data integrity | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-038 | security | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-039 | data integrity | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-040 | security | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-141 | security | confirmed | `test/requests/api/v2/crud_test.rb`, `test/requests/api/v3/jsonapi_test.rb` |
| MDA-041 | data integrity | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-042 | data integrity | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-043 | security | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-044 | security | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-045 | security | confirmed | `test/requests/api/v2/crud_test.rb` |
| MDA-046 | other | confirmed | `test/requests/api/v2/crud_test.rb` |

**MDA-026 Which path is a model.** Given `GET /api/v2/<segment>`, then the first path segment
(classified, e.g. `roles` → `Role`) must name a concrete ActiveRecord class: an unknown name
(`nonexistents`), a non-ActiveRecord class (`strings`) or an abstract one (`application_records`)
answers 404 `{"error":"Not found"}`, and the class is only inspected, never instantiated
(GET `/api/v2/tempfiles` used to create a temp file, 3.13.1). POST answers the same. Fixed in 3.25.0
([#17](https://github.com/gabrieletassoni/model_driven_api/issues/17)): before it, the body was `{"error":"StandardError"}`.

**MDA-027 Extra path segments.** Given `GET /api/v2/roles/foo/<id>`, then it is `show` of `Role`
with the last segment as id (`*path` = `roles/foo`).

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

**MDA-031 Index counts in SQL.** Given any index request, then the total is one SQL `COUNT` of the
authorized, searched scope (ORDER BY dropped, a DISTINCT scope counted as a subquery) and only the
records answered are loaded: `page=1&per=1` over three roles loads one. Fixed in 3.25.0
([#17](https://github.com/gabrieletassoni/model_driven_api/issues/17)): before it, every matching record was loaded to count them (`@q.result.length`).

**MDA-032 Ransack search.** Given `q[name_eq]=Alpha` on `GET /api/v2/roles` or the same `q` in the
body of `POST /api/v2/roles/search`, then only matching records; `q[s]=name desc` sorts. A predicate
on an attribute that is not ransackable (`q[nonexistent_eq]=1`, `q[encrypted_password_start]=$`) is
ignored, the unfiltered list is answered, and the ignored keys are logged once per request
(`[model_driven_api] Role q: nonexistent_eq ignored (not searchable)`). Fixed in 3.25.0
([#17](https://github.com/gabrieletassoni/model_driven_api/issues/17)): before it, the ignored keys were not logged.

**MDA-033 Show.** Given a record the caller may `show`, when `GET /api/v2/roles/1`, then 200
`record.to_json(json_attrs)`; a record outside the caller's conditions → 403
`{"error":"You are not authorized to access this page."}`; a missing id → 404
`{"error":"Couldn't find Role with 'id'=\"999999\""}` (the lookup runs before the check).

**MDA-034 Create body.** Given `POST /api/v2/roles`, then the attributes come from `params[:role]`,
else `params[:roles]` (the Vue stores and MyApp maintenance send the plural key); with neither
(e.g. a JSON body `{"name":"x"}`), 400 `{"error":"The body must carry the attributes under role or
roles"}` and nothing is saved. Fixed in 3.25.0 ([#17](https://github.com/gabrieletassoni/model_driven_api/issues/17)): before it, `Role.new(nil)` saved an
all-default record (201).

**MDA-035 Create and update ignore `id` and `updated_at`.** Given `role[id]=424242` or
`role[updated_at]` on create or update, then they are dropped (logged at info level) and the record
gets its own id and update time; `created_at` stays writable (MyShop FE writes it on update to
postpone a project row, survey 2026-12-13); every other column can be set (abilities decide what a
user may touch); an unknown attribute (`role[bogus]`) is `ActiveModel::UnknownAttributeError`: 500
(MDA-128). Fixed in 3.25.0 ([#17](https://github.com/gabrieletassoni/model_driven_api/issues/17)): before it, a client could set the id and both timestamps.

**MDA-036 Create authorizes the built record.** Given `can :manage, PushSubscriber, user_id: user.id`,
when the user `POST`s a PushSubscriber with another user's `user_id`, then 403 and nothing is
created; with their own `user_id`, 201; given only `can :read` on it, 403. Fixed in 3.25.0
([#18](https://github.com/gabrieletassoni/model_driven_api/issues/18)): before it, create authorized the class, so the record was created for the other user.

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
authorized as loaded, the attributes assigned, authorized again (MDA-040) and saved with `save!`, 200
with the record; a body without the model key changes nothing. A stale `lock_version` → 409
`{"error":"Attempted to update a stale object: Role."}`.

**MDA-040 Update authorizes the record after the change too.** Given
`can :manage, PushSubscriber, user_id: user.id` and the user's own subscriber, when `PUT` sets
`push_subscriber[user_id]` to another user, then 403 and nothing is saved. Fixed in 3.25.0
([#18](https://github.com/gabrieletassoni/model_driven_api/issues/18)): before it, the record was checked only as loaded, so it moved to the other user (200).

**MDA-141 Update authorizes each changed attribute.** Given only
`can :update, User, [:last_sign_in_ip], id: user.id`, when the user `PUT`s (v2) or `PATCH`es (v3) their
own record with `last_sign_in_ip`, then 200 and saved; with `email` too, 403 and nothing saved; an
attribute sent with its current value is no change and passes; another user's record 403. A key that is no
column (`role_ids`, nested attributes, a virtual writer) is authorized before it is assigned, since an
association writer saves at once: given only that rule on another user, `role_ids` is 403 and no role is
linked. `update_multi` applies the same rule to each record in one transaction. A rule without
attributes allows them all (CanCanCan), so other abilities are unchanged. This is what makes thecore_auth_commons' self-editable User attributes safe.
Added in 3.26.0 ([#41](https://github.com/gabrieletassoni/model_driven_api/issues/41)): before it, update authorized only the record, so an attribute rule opened every column.

**MDA-041 Update many.** Given `PUT|PATCH /api/v2/push_subscribers/<any>/multi?ids=1,2` (or `ids[]=`)
with a `push_subscriber` body, then the `:id` segment is ignored, the class and then every record are
authorized before anything changes (one refused → 403, nothing changed), each record is updated with
`update!` (`id`/`updated_at` dropped), and 200 `["1","2"]`. Without `ids` → 400
`{"error":"ids is required"}`; more than 200 → 400 `{"error":"At most 200 ids"}`. Fixed in 3.25.0
([#17](https://github.com/gabrieletassoni/model_driven_api/issues/17)): before it, no `ids` was a 500 (`undefined method 'split' for nil`).

**MDA-042 Destroy.** Given a record the caller may destroy, when `DELETE /api/v2/roles/1`, then 200
with an empty body; a destroy blocked by `restrict_with_error` or a `before_destroy` guard answers 422
with the record's error messages in every environment, and the record stays.

**MDA-043 Destroy many.** Given `DELETE /api/v2/roles/<any>/multi?ids=3,4` and an ability allowing it,
then every record is authorized first (one refused → 403, nothing destroyed), then destroyed with
`destroy!` in one transaction, 200 `["3","4"]`; a destroy blocked by a guard or a foreign key rolls
every destroy back (422, MDA-127); no `ids` or more than 200 → 400 as MDA-041. Fixed in 3.25.0
([#17](https://github.com/gabrieletassoni/model_driven_api/issues/17)): before it, `Relation#destroy!` did not exist: always 500, nothing destroyed.

**MDA-044 Users: the self-guard (v2 and v3).** Given the caller's own id, when `PUT|PATCH
/api/v2/users/<own id>` carries `user[admin]`, `user[locked]`, `user[role_ids]` or `user[roles]`
(or the v3 `data.attributes` equivalents), then 403 `{"error":"You cannot demote yourself"}`;
`DELETE /api/v2|v3/users/<own id>` → 403 `{"error":"You cannot delete yourself"}`; a body without
`user` is no error (200). Other users' records are left to the abilities. Fixed in 3.25.0
([#18](https://github.com/gabrieletassoni/model_driven_api/issues/18)): before it, a body without `user` or a self-delete answered 500 in v2.

**MDA-045 Users: own secrets and password.** Given the caller's own id, when `PATCH
/api/v2|v3/users/<own id>` writes a hidden secret column of User (`encrypted_password`,
`reset_password_token`, ...), then 403 `{"error":"You cannot change encrypted_password: use password
and password_confirmation"}`; `user[password]` with `user[password_confirmation]` changes the
password (Devise hashes it). Fixed in 3.25.0 ([#18](https://github.com/gabrieletassoni/model_driven_api/issues/18)): before it, `role_ids` (privilege
escalation where abilities allow self-update) and a raw `encrypted_password` passed.

**MDA-046 Answers in the client's language.** Given `Accept-Language: en` (or `it`), then
`I18n.locale` follows it for the request (validation messages in that language).


## API v3 JSON:API

JSON:API on the same models: `Api::V3::ApplicationController` (`index`, `show`, `create`,
`update`/`patch`, `destroy`, `apply_filters`, `apply_sorting`, `page_number`, `page_size`,
`jsonapi_attributes`, `requested_includes`, `default_includes`, `sparse_fields`, `serializer_opts`,
`render_existing`), `Api::V3::UsersController`, v3 routes, `application/vnd.api+json` parsing
(boot seam). Serializers come from `Api::V3::SerializerFactory`
([Serialization](#serialization-options-and-hidden-secrets)). Authentication, model resolution and
`find_record` are v2's.

Callers: no frontend calls `/api/v3/` (GitLab search, default branches; MyBooking and MyApp FE
repositories not indexed). The v3 contract is held by this gem's tests and ADRs 0001-0005 only.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-047 | security | confirmed | `test/requests/api/v3/jsonapi_test.rb` |
| MDA-048 | other | confirmed | `test/requests/api/v3/jsonapi_test.rb` |
| MDA-049 | other | confirmed | `test/requests/api/v3/jsonapi_test.rb` |
| MDA-050 | other | confirmed | `test/requests/api/v3/jsonapi_test.rb` |
| MDA-051 | data integrity | confirmed | `test/requests/api/v3/jsonapi_test.rb` |
| MDA-052 | security | confirmed | `test/requests/api/v3/jsonapi_test.rb` |
| MDA-053 | other | confirmed | `test/requests/api/v3/jsonapi_test.rb` |
| MDA-054 | data integrity | confirmed | `test/requests/api/v3/jsonapi_test.rb` |
| MDA-055 | security | confirmed | `test/requests/api/v3/jsonapi_test.rb` |
| MDA-168 | security | confirmed | `test/requests/api/user_self_guard_test.rb` |
| MDA-056 | data integrity | confirmed | `test/requests/api/v3/jsonapi_test.rb` |
| MDA-057 | security | confirmed | `test/requests/api/v3/jsonapi_test.rb` |

**MDA-047 Index filters and sort.** Given `GET /api/v3/roles`, then only `accessible_by(:index)`
records; `filter[name]=x` matches exactly, `filter[name][]=a&filter[name][]=b` matches either; a
filter on a field outside `ransackable_attributes` (`filter[encrypted_password]`) is ignored;
`sort=-name,bogus` orders by `name` descending and ignores fields outside
`ransortable_attributes` ∩ columns. `filter=abc` (not a hash) → 400 `{"error":"The filter parameter
must be a hash, e.g. filter[name]=x"}`. Fixed in 3.25.0 ([#19](https://github.com/gabrieletassoni/model_driven_api/issues/19)): before it, a 500.

**MDA-048 Index envelope and pagination.** Given one role, then 200
`{"data":[{"id":"10","type":"roles","attributes":{...},"relationships":{...}}],"included":[],"meta":{"total":1}}`;
empty → 200 `{"data":[],"included":[],"meta":{"total":0}}` (never 404). `page[number]` defaults to
1, `page[size]` to Pagy's 20, at most `MODEL_DRIVEN_API_MAX_PAGE_SIZE` (default 1000, the OpenAPI
`maximum`); a value that is not a positive integer or above the cap → 400 naming it
(`page[size] must be between 1 and 1000`, `page[number] must be a positive integer`); a page past
the last (`page[number]=99`) → 200 with empty `data` and the real `meta.total`. Fixed in 3.25.0
([#19](https://github.com/gabrieletassoni/model_driven_api/issues/19)): before it, those cases were 500s and `page[size]` had no upper bound.

**MDA-049 Sideloading and sparse fieldsets.** Given `json_attrs[:include]` on the model (Role:
`users` with `only: [:id]`), then those relationships are sideloaded in `included` by default;
`include=` (empty) drops `included`; `include=users` chooses; an association the serializer doesn't
declare (`include=bogus`) → 400 `{"error":"The include parameter names an unknown relationship:
bogus"}` (index and show). `fields[roles]=name` returns only `name` in `attributes`. Fixed in 3.25.0
([#19](https://github.com/gabrieletassoni/model_driven_api/issues/19)): before it, `UnsupportedIncludeError`, a 500.

**MDA-050 Show.** Given `GET /api/v3/roles/10`, then 200 `{"data":{...},"included":[...]}` after
`authorize! :show` on the record; missing → 404 as MDA-033.

**MDA-051 Create.** Given `POST /api/v3/roles` with `{"data":{"attributes":{"name":"v3new"}}}`, then 201
with the resource; `id` and `updated_at` are dropped as in MDA-035; with no `data` at all, an
all-default record is saved.

**MDA-052 v3 create authorizes the built record.** Given `can :manage, PushSubscriber, user_id: user.id`,
when `POST /api/v3/push_subscribers` with another user's `user_id`, then 403 (as MDA-036); v3 update
re-authorizes after the change as MDA-040. Fixed in 3.25.0 ([#18](https://github.com/gabrieletassoni/model_driven_api/issues/18)): before it, 201.

**MDA-053 Update and destroy.** Given `PATCH` or `PUT` `/api/v3/roles/10` with `data.attributes`, then
200 with the resource; the OpenAPI spec documents PUT as an alias of PATCH;
`DELETE /api/v3/roles/10` → 204 with no body; a blocked destroy → 422 (MDA-127). Fixed in 3.25.0
([#19](https://github.com/gabrieletassoni/model_driven_api/issues/19)): before it, PUT was routed but undocumented.

**MDA-054 v3 ignores `a`.** Given `?a=x` on a v3 CRUD action, then it is ignored (200); only v3 custom
actions read `a`/`json_attrs` (400 if not a hash, MDA-107).

**MDA-168 The self-guard follows the record.** Given the caller's own User record, when it is updated or deleted
through any path that reaches it (`users/1`, `user/1`, `users/01`, v2 `users/0/multi?ids=1`), then the rule of
MDA-044 and MDA-045 applies: 403, and in a multi action no record changes. So it does for other spellings of the
attributes (`admin(1i)`, `attributes: {admin: true}`, `role_user_ids`), and v3 `attributes` that are no object are
no attributes. Other Users' records, roles reached from the other side (`PUT /roles/1` with `user_ids`,
`POST /role_users`) and a `/custom_action/` route stay with the abilities and the action.

**MDA-055 v3 users: the self-guard.** The rule of MDA-044 and MDA-045 (`ApiUserSelfGuard`, shared with
v2) on `data.attributes`: own `admin`/`locked`/roles → 403 `{"error":"You cannot demote
yourself"}`, `DELETE /api/v3/users/<own id>` → 403 `{"error":"You cannot delete yourself"}`, a body
without attributes → 200. Deleting another user: 204. Fixed in 3.25.0 ([#18](https://github.com/gabrieletassoni/model_driven_api/issues/18)): before it, v3
let a user delete themselves.

**MDA-056 Idempotent create in v3.** As MDA-037, the existing record answered 200 in a JSON:API
envelope.

**MDA-057 v3 shows what v2 shows.** Given a User, then v3 default `attributes` leave out what the
model's default `serializable_hash` leaves out (Devise's `remember_created_at`, `sign_in_count`,
`current_sign_in_at`, `last_sign_in_at`, `current_sign_in_ip`, `last_sign_in_ip`), as v2 does;
`encrypted_password` is in neither (MDA-123). Fixed in 3.25.0 ([#19](https://github.com/gabrieletassoni/model_driven_api/issues/19)): before it, v3 read
`json_attrs` only and served Devise's sign-in tracking.


## Custom actions and subject sessions

Actions that are not CRUD: `Api::CustomActionDispatcher` (`lib/api/custom_action_dispatcher.rb`:
`call`, `name`, `action?`, `endpoint_action?`, `extract_bearer`), `NonCrudEndpoints`
(`lib/non_crud_endpoints.rb`: `public_action`, `subject_action`, `subject_login_action`,
`forget_subject_action`, the registries, `action?`, `desc`/`definitions`), `check_for_custom_action`,
`authorize_custom_action!` and the `security.authorize_custom_actions` switch, `custom_action?`,
`public_custom_action?`, `endpoint_model_name` (v2 controller), the custom-action routes
(`/:ctrl/custom_action/:action_name(/:id)` in v2 and v3, all verbs), `ApiSubjectSessionRequests`
(`lib/concerns/api_subject_session_requests.rb`), `Api::SubjectSession` (`lib/api/subject_session.rb`,
ADR 0007) `EndpointValidationError` (`lib/endpoint_validation_error.rb`) and the subjects' OAuth sign-in
(`Api::SubjectOauth`, `Api::SubjectLoginCode`, `Api::V2::Auth::SubjectOauthController`, ADR 0008). Removed in 3.25.0 (#20):
`validate_request`, the unused private `get_type`, and the shipped sample `Endpoints::TestApi`/`TestApi`
(now a Dummy app sample, MDA-074).

Callers. `NonCrudEndpoints` subclasses with actions: ACME host `Endpoints::Task#progress`,
`Endpoints::Report#pdf`, `Endpoints::FreeReport#pdf` (`config/initializers/*_concern.rb`, own checks
through `PdfActionAuthorization` / `User.find(params[:current_user_id])`) and the public
`Endpoints::PushSubscriber#server_time_zone`; myapp `Task#set_assistants`, `Task#deep_destroy`,
`TimeTable#worked_hours` and the five `analytics_*` (own checks), `Assignment#bulk_update_position`
(no check); mystore-acme `Pick#bulk_create`, `Package#save_pdf_report_to_smb_share`;
mystore-initech nine `bulk_upsert` and `Stock#get_actual_stock`; thecore-tracker-interfaces
`get_announcements`, `set_antenna_power`; thecore-tracker-models `ProjectRow#bulk_insert`;
thecore-tracker-tracks five `Track` actions; thecore_print_commons `Printer#print_single_barcode` and
zpl_management's four printer actions (added by `include`, so absent from OpenAPI's
`instance_methods(false)`); mysensor `CollectedDatum#injest_data`; connector-example-erp
`NavSyncRun#start_item_sync` (own `authorize!`). Class-method actions: myshop_models
`custom_action_bulk_update_rows`, `custom_action_bulk_update_signatures` (no check). Subject sessions:
myshop-globex only (`config/initializers/employee_session.rb`: finder, `id_param =
:current_employee_id`, `key_purpose`; `Endpoints::Employee` `request_otp`, `verify_otp` (sets
`params[:response_headers]`), `packages`; `lib/employee_session_token.rb`). Frontends: MyShop FE
`tables.js:244`, MyStore FE `tables.js:440`, MyApp planner (worked hours, Gantt, push,
analytics), MyApp maintenance (report, free report, free task, messages, push).

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-058 | host contract | confirmed | `test/requests/api/custom_actions_test.rb` |
| MDA-059 | security | confirmed | `test/requests/api/custom_actions_test.rb` |
| MDA-060 | host contract | confirmed | `test/requests/api/custom_actions_test.rb` |
| MDA-061 | security | confirmed | `test/requests/api/custom_actions_test.rb` |
| MDA-062 | security | confirmed | `test/requests/api/custom_actions_test.rb` |
| MDA-063 | other | confirmed | `test/requests/api/custom_actions_test.rb` |
| MDA-064 | security | confirmed | `test/requests/api/custom_actions_test.rb` |
| MDA-065 | security | confirmed | `test/requests/api/subject_actions_test.rb` |
| MDA-066 | security | confirmed | `test/requests/api/subject_actions_test.rb` |
| MDA-067 | host contract | confirmed | `test/requests/api/subject_actions_test.rb` |
| MDA-068 | security | confirmed | `test/requests/api/subject_actions_test.rb` |
| MDA-069 | security | confirmed | `test/lib/api/subject_session_test.rb` |
| MDA-070 | host contract | confirmed | `test/requests/api/subject_session_refusals_test.rb` |
| MDA-071 | security | confirmed | `test/requests/api/subject_session_refusals_test.rb` |
| MDA-072 | other | confirmed | `test/lib/non_crud_endpoints_test.rb` |
| MDA-073 | other | confirmed | `test/requests/api/custom_actions_test.rb` |
| MDA-074 | security | confirmed | `test/requests/api/custom_actions_test.rb` |
| MDA-144 | host contract | confirmed | `test/requests/api/subject_oauth_test.rb` |
| MDA-145 | host contract | confirmed | `test/requests/api/subject_oauth_failures_test.rb` |
| MDA-146 | security | confirmed | `test/requests/api/subject_oauth_test.rb` |
| MDA-147 | security | confirmed | `test/requests/api/subject_oauth_test.rb`, `test/requests/api/subject_login_code_test.rb` |
| MDA-148 | security | confirmed | `test/requests/api/subject_oauth_settings_test.rb` |
| MDA-149 | security | confirmed | `test/requests/api/subject_oauth_settings_test.rb`, `test/initializers/subject_oauth_boot_test.rb` |
| MDA-150 | host contract | confirmed | `test/requests/api/subject_login_code_test.rb` |
| MDA-151 | security | confirmed | `test/requests/api/subject_login_code_refusals_test.rb` |
| MDA-152 | security | confirmed | `test/requests/api/subject_login_code_test.rb` |
| MDA-153 | host contract | confirmed | `test/requests/api/subject_oauth_start_test.rb` |
| MDA-154 | host contract | confirmed | `test/requests/api/subject_oauth_start_test.rb` |
| MDA-155 | security | confirmed | `test/requests/api/subject_oauth_start_test.rb` |
| MDA-165 | security | confirmed | `test/requests/api/custom_action_name_test.rb` |
| MDA-166 | security | confirmed | `test/requests/api/custom_action_name_test.rb` |
| MDA-167 | security | confirmed | `test/requests/api/custom_action_name_test.rb` |

**MDA-058 Two ways to call an action.** Given an endpoint action `Endpoints::Role#echo(params)`
returning `[body, 201]`, when `GET /api/v2/roles/custom_action/echo` (or `/api/v3/...`, or any verb on
`/:ctrl/custom_action/:action_name/:id`), then the action's status (200 when it returns a bare body)
with `body.to_json(json_attrs)` as plain JSON (never JSON:API); the same through
`GET /api/v2/roles?do=echo` on any CRUD route (`?do=` also reaches `self.custom_action_<name>(params)`
class methods of the model, tried first). `?do=<name>-<token>` dispatches `<name>`: the documented
form of machine clients (RFID readers' `tracks?do=inventory_sink-<token>`), whose token
thecore-example-overrides' `AuthorizeMachine2Machine` reads after the first dash. A non-hash `a` on a
custom action → 400 (MDA-107). Fixed in 3.25.0 ([#20](https://github.com/gabrieletassoni/model_driven_api/issues/20), frontend survey 2026-12-13): before it,
`?do=<name>-<token>` looked for an action named with the token (500).

**MDA-059 Which actions CanCan checks.** Given `?do=` on index, show, update or destroy, then the CRUD
check runs first (`authorize! :index, Role`, or the loaded record). Given the setting
`security.authorize_custom_actions` off or unset (the default in 3.25.0), the `/custom_action/` form
runs no CanCan check: each action authorizes itself, or not. Given it `"true"` (also `1`, `yes`,
`on`), every custom action of either form first needs `can :<action>, <loaded record or model>`
(`can :echo, Role`), 403 otherwise; public actions on their own route and subject actions are exempt. A host turns it on only
after its abilities cover every action its frontends call and the frontend developer confirmed.
Fixed in 3.25.0 ([#20](https://github.com/gabrieletassoni/model_driven_api/issues/20)): before it, no switch existed.

**MDA-060 What an action receives.** Given an authenticated request, then `params` (all request
parameters, `request.parameters`) gain `current_user_id` (integer), `request_url`, `remote_ip`,
`request_verb`, `request_id` (3.25.0) and `token` (the bearer token without `Bearer `, nil without one); client values under
these names are overwritten.

**MDA-061 Public actions.** Given `public_action :vapid_public_key`, when it is called with no token,
then it runs (200) with no `Token` header and no CanCan; with a token, it is still served.

**MDA-062 A public action gets no client `current_user_id`.** Given a public action, when the request
carries `current_user_id=999`, then the action receives `params[:current_user_id] == nil`;
`response_headers` sent by the client are dropped too. Fixed in 3.25.0 ([#20](https://github.com/gabrieletassoni/model_driven_api/issues/20)): before it, the
client's `"999"` reached the action.

**MDA-063 Unknown action.** Given `GET /api/v2/roles/custom_action/nope` or `?do=nope`, then 404
`{"error":"Not found"}`. Fixed in 3.25.0 ([#20](https://github.com/gabrieletassoni/model_driven_api/issues/20)): before it, `NoMethodError`, a 500.

**MDA-064 Only the endpoint's own methods are actions.** Given an `Endpoints::<Model>` class, then an
action is a public method the class, an endpoint superclass or a module they include defines
(zpl_management's printer actions come from a module): `validate_request`, `to_json`, `result`,
`result=`, `instance_variables`, `definitions`, `hash` (NonCrudEndpoints', Object's, Kernel's,
Active Support's) answer 404. Fixed in 3.25.0 ([#20](https://github.com/gabrieletassoni/model_driven_api/issues/20)): before it, every public instance method
was an action (`to_json` 200, `result=` echoed the params, `instance_variables` 500).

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
`Endpoints::<the path's model>` is loaded (`safe_constantize`) before the checks, once per request; it never falls back to a top-level constant.

**MDA-073 OpenAPI descriptions are documentation only.** `self.desc 'Model', :action, {...}` stores
the action's OpenAPI definition (used by `info/openapi`); nothing validates a request against it.
Fixed in 3.25.0 ([#20](https://github.com/gabrieletassoni/model_driven_api/issues/20)): before it, a `validate_request` placeholder (doing nothing) was called
before every action and was itself callable as an action.

**MDA-074 No sample endpoint in hosts.** The gem ships no endpoint of its own but PushSubscriber's:
`/api/v2/test_api/custom_action/test` → 404, `TestApi` is not defined, and `Api::ModelResolver` lets
only concrete ActiveRecord models through. The sample lives in the Dummy app
(`test/dummy/app/models/endpoints/role_user.rb`, `ping`). Fixed in 3.25.0 ([#20](https://github.com/gabrieletassoni/model_driven_api/issues/20)): before it,
`Endpoints::TestApi#test` answered any authenticated user in every host, echoing the caller's params
and bearer token.


**MDA-144 A subject back from the provider.** Given `SUBJECT_OAUTH_RETURN_URL` =
`https://app.example.com/#/` and a configured provider, when the browser comes back on
`/auth/subject/:provider/callback`, then `Api::SubjectSession.oauth_resolver` is called with the verified
`email:` and its `[reason]` sends the browser to `https://app.example.com/#/?error=<reason>`. The Users'
`/auth/:provider/callback` (MDA-020) answers as before.

**MDA-145 Failures.** Cancelled at the provider (`access_denied`) → `error=cancelled`; any other OmniAuth
failure (lost state, provider unreachable, a start without the CSRF token) → `error=provider_error`, its
reason in the log. A POST to the callback without the session's CSRF token → `provider_error` too, and the
host is not asked (3.27.1). A failure of the Users' sign-in stays with the handler it had (Devise's).

**MDA-146 Verified email only.** The email is `request.env["omniauth.auth"]`'s, never a parameter; a callback
no strategy verified → `provider_error`. A blank email → `account_not_enabled` without asking the host or
trying another claim, and the log says `the provider sent no email claim`.

**MDA-147 Accepted, or no answer.** `[:ok, subject]` creates no User and puts no token in the URL or the
headers: the browser goes back with `?code=<login code>` (43 URL-safe characters). No resolver, or one that raises →
`provider_error`; one that answers nothing → `account_not_enabled`. No email in the log.

**MDA-148 Entra ID on a single tenant.** With `ENTRA_TENANT_ID` missing, `common`, `organizations`,
`consumers` or the id of `consumers`, in any letter case, the subjects' stack has no `microsoft`.

**MDA-149 The return URL.** Only from the environment, whatever the request asks; the parameters go at its
very end, after a `#`, with `&` when that part already has a query. Unset, or no http(s) address: no route,
no middleware, 404 on the callback; the start's path is then the CRUD catch-all's (401 without a JWT). Read at boot.

**MDA-150 The exchange.** Given a login code issued less than 60 seconds ago and the verifier of the
challenge in the session when the subject came back (S256, RFC 7636), when the host's subject login action
calls `Api::SubjectLoginCode.redeem(code:, verifier:)`, then the subject, once.

**MDA-151 No session.** `redeem` answers nil, whatever is wrong: a code unknown, spent, 60 seconds old or no
string, a wrong or missing verifier (which spends the code), a subject no longer there. Without a challenge in
the session an accepted subject gets no code: `provider_error`, no email in the log. A challenge serves one
sign-in.

**MDA-152 The table.** `subject_login_codes` keeps the SHA-256 of the code, never the code; each issue deletes
the expired rows. No CRUD (404), no `info/schema`, no `raw/sql` (MDA-093).

**MDA-153 The start.** Given `SUBJECT_OAUTH_RETURN_URL` and a configured provider, when the app navigates to
`GET /api/v2/auth/subject/:provider?challenge=<S256 of its verifier>`, then a page that at once POSTs the
session's CSRF token to `/auth/subject/:provider`, which redirects to the provider with
`prompt=select_account` and the subjects' redirect URI. The code the subject comes back with (MDA-150) answers
to that challenge's verifier only.

**MDA-154 A start that cannot work.** A provider not configured, or a challenge missing or not 43 URL-safe
Base64 characters, or a query Rails cannot read (`%FF`) → back to the app with `error=provider_error`, the reason in the log.

**MDA-155 The start's page.** `Cache-Control: no-store`; a Content-Security-Policy of its own, whatever the
host's: only its own script, no framing, no `form-action` (Chrome would refuse the redirect to the provider).

**MDA-165 The route wins over `do=`.** Given a public action, when `GET
/api/v2/roles/custom_action/open_to_all?do=user_only`, then `open_to_all` runs, never `user_only`. `?do=` on a
CRUD path names an action too, but never skips the JWT, whatever the action.

**MDA-166 No parameter names an action or a model.** Given `action_name`, `ctrl` or `path` in the query or the
body, then they change nothing: 401 without credentials (CRUD, `info/*`, `raw/sql`, v2 and v3), 403 to a User
without the permission (`show`, `destroy`), and the model is the path's. An endpoint without a model of its name
has no public or subject action.

**MDA-167 `do=` and subjects.** A subject action runs only by its route. Asked with `?do=`, a User's JWT answers
401 and a subject's token does not pass the CRUD permission check; the subject id and `response_headers` a client
sends are dropped as on the route.

## PushSubscriber endpoints

The Web Push custom actions of `Endpoints::PushSubscriber` (`app/models/endpoints/push_subscriber.rb`):
`vapid_public_key` (public), `subscribe`, `send_push` (single and bulk), `broadcast_push`,
`acknowledge`; private `send_push_single`, `send_push_bulk`, `broadcast_push_all`. They use
thecore_backend_commons' `PushSubscriber`, `PushMessage`, `PushDispatchJob` and
`ThecoreBackendCommons::PushNotificationService` (in the gemspec closure). JSON shapes come from
`ModelDrivenApiPushSubscriber`/`ModelDrivenApiPushMessage` ([Serialization](#serialization-options-and-hidden-secrets)).

Callers: ACME host `config/initializers/push_subscriber_concern.rb` (adds the public
`server_time_zone`); MyApp maintenance `src/hooks/push/usePushSubscription.jsx:39,57` (VAPID key,
subscribe) and `src/hooks/communications/useSendMessage.jsx:42`; MyApp planner
`src/hooks/push/usePushNotifications.jsx:86,112`.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-075 | host contract | confirmed | `test/requests/api/v2/push_subscriber_test.rb` |
| MDA-076 | host contract | confirmed | `test/requests/api/push_endpoints_test.rb` |
| MDA-077 | security | confirmed | `test/requests/api/push_endpoints_test.rb` |
| MDA-078 | security | confirmed | `test/requests/api/push_endpoints_test.rb` |
| MDA-079 | security | confirmed | `test/requests/api/push_endpoints_test.rb` |
| MDA-080 | security | confirmed | `test/requests/api/push_endpoints_test.rb` |
| MDA-081 | security | confirmed | `test/requests/api/push_endpoints_test.rb` |

**MDA-075 VAPID public key.** Given the setting `vapid.public_key`, when `GET
/api/v2|v3/push_subscriber/custom_action/vapid_public_key` with or without a token, then 200
`{"vapid_public_key": <raw>}` (`null` when unset).

**MDA-076 Subscribe.** Given an authenticated user (no CanCan rule needed), when `POST
.../subscribe` with `endpoint`, `p256dh`, `auth`, `user_agent`, then `PushSubscriber.subscribe_for`:
201 for a new endpoint, 200 when the endpoint exists (keys updated, `expired_at` reset), body the
subscriber with `user: {id, email}` and without `p256dh`/`auth` (write-only: never readable through
the API, `a[only]` and v3 included); no `endpoint` → 422 `{"error":"Validation failed: Endpoint can't
be blank"}`. Fixed in 3.25.0 ([#24](https://github.com/gabrieletassoni/model_driven_api/issues/24)): before it, the keys were answered to anyone who could
read push subscribers.

**MDA-077 Send to one subscriber.** Given a user with `can :create, PushMessage` and any active
subscriber, when `POST .../send_push` with `push_subscriber_id`, `title`, `body` (optional `url`,
`icon`), then the message is saved with `sender_user_id` the caller and dispatched synchronously,
201 with the message; without the ability → 403 `{"error":"You are not authorized to access this
page."}`, nothing saved; unknown or expired subscriber → 404 `{"error":"Subscriber not found"}`;
missing `title` or `body` → 422. Fixed in 3.25.0 ([#21](https://github.com/gabrieletassoni/model_driven_api/issues/21)): before it, any authenticated user
could push to anyone's devices, with no sender.

**MDA-078 Send to many.** Given `push_subscriber_ids: [2, 9999]` and the ability of MDA-077, then one
message per active subscriber through `insert_all` (no validations, no callbacks), one
`PushDispatchJob` each, 201 `{"created":[...],"failed":[9999]}`; `sender_user_id` is the caller, a
client `sender_user_id` is ignored. Fixed in 3.25.0 ([#21](https://github.com/gabrieletassoni/model_driven_api/issues/21)): before it, the sender was the
client's `sender_user_id` (any user id).

**MDA-079 Broadcast.** Given a user with `can :broadcast_push, PushMessage`, when `POST
.../broadcast_push` with `title` and `body` (optional `url`, `icon`, `message_type`, default
`"communication"`), then one message per subscriber with `expired_at IS NULL`, `sender_user_id` the
caller, one job each, 201 `{"enqueued":N}`; without the ability (`can :create` is not enough) → 403.
Fixed in 3.25.0 ([#21](https://github.com/gabrieletassoni/model_driven_api/issues/21)): before it, any authenticated user could broadcast.

**MDA-080 Acknowledge.** Given a message to one of the caller's subscribers, when `POST
.../acknowledge` with `push_message_id` and `received`/`read` truthy, then `received_at`/`read_at`
is set once (never overwritten) and 200 with the message; someone else's message or an unknown id →
404 `{"error":"Message not found"}`, nothing changed. Fixed in 3.25.0 ([#21](https://github.com/gabrieletassoni/model_driven_api/issues/21)): before it, anyone
could read and mark any message.

**MDA-081 Errors inside send and broadcast.** Given an unexpected error in `send_push` or
`broadcast_push`, then 500 `{"error":"Push could not be sent"}` in every environment, and the
exception's class and message are logged with the request id (`params[:request_id]`). Fixed in 3.25.0
([#21](https://github.com/gabrieletassoni/model_driven_api/issues/21)): before it, the exception's message went to the client.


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

Callers: MyShop FE `src/store/thecore/tables.js:90,103` and MyStore FE `tables.js:109,140` (v2,
`json_agg(...) AS result`); contract tests in myshop-default and myshop-globex
`test/integration/raw_sql_test.rb` and mystore-acme `test/integration/raw_sql_test.rb` (v2 and
v3); mystore-initech `bin/labs-sql` and `test/rest/*.http`. `IntegrationLog` exists only in the
ACME host (`app/models/integration_log.rb`: `severity`, `description`, `data` jsonb). No deploy sets
`RAW_SQL_ENFORCE=false`; nothing calls `thecore:db:raw_grants` but the seed hook and the migration.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-082 | security | confirmed | `test/requests/api/raw_sql_test.rb` |
| MDA-083 | host contract | confirmed | `test/requests/api/raw_sql_test.rb` |
| MDA-084 | host contract | confirmed | `test/requests/api/raw_sql_test.rb` |
| MDA-085 | security | confirmed | `test/requests/api/raw_sql_test.rb` |
| MDA-086 | security | confirmed | `test/requests/api/raw_sql_test.rb` |
| MDA-087 | security | confirmed | `test/requests/api/raw_sql_test.rb` |
| MDA-088 | security | confirmed | `test/requests/api/raw_sql_grants_test.rb` |
| MDA-089 | security | confirmed | `test/requests/api/raw_sql_test.rb` |
| MDA-090 | security | confirmed | `test/requests/api/raw_sql_test.rb` |
| MDA-091 | host contract | confirmed | `test/requests/api/raw_sql_test.rb` |
| MDA-092 | other | confirmed | `test/requests/api/raw_sql_test.rb` |
| MDA-093 | security | confirmed | `test/lib/raw_sql_grants_test.rb` |
| MDA-094 | host contract | confirmed | `test/lib/raw_sql_grants_test.rb` |
| MDA-095 | security | confirmed | `test/requests/api/raw_sql_grants_test.rb` |
| MDA-142 | other | confirmed | `test/lib/raw_sql_grants_concurrency_test.rb` |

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

**MDA-089 Reduced protection fails closed.** Given the role missing, not usable, or with `set_config`
still executable (`RawSqlGrants.reasons` not empty, e.g. `["set_config_executable"]` on a database
where the grants never ran), then every query answers `{"error":"raw_sql_rejected","reason":
"protection_reduced"}` (v3 422, v2 400), `RAW_SQL_ENFORCE=false` included; given
`RAW_SQL_ALLOW_REDUCED=true` (case and spaces ignored), then the query runs as the app's own role with
the parser, `READ ONLY` and the limits only (secrets and server files readable: an explicit opt-in).
Fixed in 3.25.0 ([#22](https://github.com/gabrieletassoni/model_driven_api/issues/22)): before it, reduced protection served `SELECT encrypted_password FROM
users`, `pg_read_file('/etc/hostname')` and `pg_authid` to any authenticated user. All 11 Labs
backends had full protection on 2026-12-13 (read-only check).

**MDA-090 `RAW_SQL_ENFORCE=false`.** Given the variable `"false"` (case and spaces ignored: `" FALSE "`
too; `"0"` does not), when a query is rejected by the parser or the size cap, then it is logged and
run again the old way (regex `^(WITH .+)?SELECT `, the statements as written, in a rolled-back
transaction, as `thecore_raw` when the protection is full, no limits): `SELECT 1 AS x; SELECT 2 AS y`
→ 200 `[{"y":2}]`; `SELECT current_user AS who FOR UPDATE` → `[{"who":"thecore_raw"}]`. A
`not_permitted` or `protection_reduced` rejection and a failed query (timeout, error, oversize) are
never rerun. The rerun's errors answer the enforced body (`{"error":"raw_sql_failed","reason":
"query_error","sqlstate":"22012"}`, v3 422, v2 400). Fixed in 3.25.0 ([#22](https://github.com/gabrieletassoni/model_driven_api/issues/22)): before it,
`not_permitted` queries were rerun as the app's role (`SELECT encrypted_password FROM users` served
the hashes even under full protection) and the rerun answered v3 with PostgreSQL's message.
Since 3.26.3 the rerun takes only `SELECT` statements: a query holding any other statement, or one the
parser cannot read, answers `{"error":"raw_sql_rejected","reason":"only_single_select"}`.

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
`thecore_settings`, `used_tokens`, `push_subscribers`, `subject_login_codes`, `action_mailbox_inbound_emails`,
`integration_logs`; a per-column grant leaving out names matching
`passw|secret|token|_key|crypt|salt|certificate|otp|ssn|cvv|cvc`; only `security_invoker` views;
default privileges for new tables; `EXECUTE` on every `pg_catalog` overload of `DENIED_FUNCTIONS`
revoked from `PUBLIC` and the role. Not superuser → nothing changed, a warning, `:skipped`.
A role whose attributes someone changed (`LOGIN`, `INHERIT`, `CREATEDB`...) gets them back at the next run.

**MDA-142 Concurrent runs.** Given a cluster without the role, when several sessions run `apply!` at
once, in the same database and in two databases of the cluster (Rails' parallel test workers, deploys),
then every one returns `:applied` and both databases end up protected. Fixed in 3.26.1
([#37](https://github.com/gabrieletassoni/model_driven_api/issues/37)): before it, the losers failed with
a unique violation on `pg_authid_rolname_index` or "tuple concurrently updated", and the MyShop hosts
carried a retry in their tests. Sessions of one database take turns on a transaction-level advisory lock;
across databases `CREATE ROLE` also tolerates `unique_violation` and `ALTER ROLE` runs only when an
attribute is wrong.

**MDA-094 When the grants run.** The migration `ApplyThecoreRawGrants` the first time; then
`rails thecore:db:raw_grants` at the end of every `thecore:db:seed` (prints `thecore_raw grants
applied` or `... skipped: the database user is not superuser`), whatever order the engines load in.

**MDA-095 Reporting the protection.** `GET /api/v2|v3/info/raw_sql` (authenticated) → 200
`{"protection":"full"|"reduced","reasons":[...],"enforce":true|false}`; at `rails server` boot a
warning when reduced (never an exception, also when the database can't be asked).


## info and OpenAPI

`Api::V2::InfoController` (`version`, `roles`, `heartbeat`, `ntp`, `raw_sql` (in
[raw/sql](#rawsql)), `translations`, `schema`, `dsl`, `settings`, `openapi` alias `swagger`),
`Api::V3::InfoController` (`openapi`/`swagger` only), `ModelDrivenApi.app_version`, `Api::OpenApi::Base`,
`::V2`, `::V3` (`lib/api/open_api/`). `version` skips authentication; `swagger`/`openapi` take a JWT or a
signed-in Devise session (`authenticate_openapi_request`, 3.25.0); the others authenticate as any
request (subjects only on `ntp`, MDA-070).

Callers: no frontend reads `info/openapi`; thecore_ui_commons' own `/info/swagger` page redirects to
it (UIC-005); `info/version` is read by support and the Labs version checks (`GET
/api/v2/info/version` on each host); `info/settings` by frontends for public values
(`vapid.public_key`); `info/ntp` by MyBooking employees (subject sessions).

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-096 | host contract | confirmed | `test/requests/api/v3/info_test.rb` |
| MDA-097 | security | confirmed | `test/requests/api/info_endpoints_test.rb` |
| MDA-098 | security | confirmed | `test/requests/api/v3/info_test.rb` |
| MDA-099 | host contract | confirmed | `test/requests/api/v3/info_test.rb` |
| MDA-100 | host contract | confirmed | `test/requests/api/info_endpoints_test.rb` |
| MDA-101 | other | confirmed | `test/requests/api/info_endpoints_test.rb` |
| MDA-102 | security | confirmed | `test/initializers/default_json_attrs_test.rb` |
| MDA-103 | security | confirmed | `test/initializers/default_json_attrs_test.rb` |
| MDA-104 | security | confirmed | `test/requests/api/info_settings_test.rb` |
| MDA-140 | security | confirmed | `test/requests/api/info_settings_test.rb` |

**MDA-096 Version.** Given a `version` file in `Rails.root` containing `"3.23.95\n"`, when `GET
/api/v2|v3/info/version` without a token, then 200 `{"version":"3.23.95"}`; without the file,
`{"version":null}`.

**MDA-097 OpenAPI needs a User.** Given no token, when `GET /api/v2/info/openapi` (or `swagger`, or
v3), then 401; given a valid JWT, or a signed-in Devise session of an active user on the same host
(thecore_ui_commons' Swagger page fetches the spec same-origin), then 200 with an OpenAPI 3.0.0
document: `info.title` `"<main.app_name> API"` (`" API"` when unset), `servers[0].url`
`<scheme>://<host>:<port>/api/v2` (v3: `/api/v3`), bearer security, and paths for every
`ApplicationRecord` subclass (columns and types, CRUD, search, custom actions from
`Endpoints::<Model>.instance_methods(false)` and their `desc`), `/authenticate`, `/raw/sql`,
`/info/*`. Generating it instantiates every model (`Model.new`). A locked user's session gets 401.
`info/version` stays public. Fixed in 3.25.0 ([#23](https://github.com/gabrieletassoni/model_driven_api/issues/23)): before it, the document (every table,
column and custom action of the installation) was public.

**MDA-098 Roles.** Given any authenticated user, when `GET /api/v2|v3/info/roles`, then 200 with every
Role (`Role.all.to_json`, all columns), no CanCan check.

**MDA-099 Heartbeat.** Given an authenticated user, then 200 with `current_user.to_json` (the model's
default serializable hash: `id, email, created_at, updated_at, admin, lock_version, locked, …`, no
`encrypted_password`), and a renewed `Token`; 401 without a token.

**MDA-100 Server clock.** Given an authenticated user or subject, then 200
`{"server_time_utc":"2026-12-13T10:26:10.224Z"}`.

**MDA-101 Translations.** Given `GET /api/v2/info/translations`, then 200 with the whole I18n tree of
`locale` (default `it`, e.g. `{"ransack":{"search":"cerca",...}}`); `locale=en` the English tree;
an unavailable locale (`xx`) answers the `it` tree. Fixed in 3.25.0 ([#23](https://github.com/gabrieletassoni/model_driven_api/issues/23)): before it,
`I18n::InvalidLocale`, a 500.

**MDA-102 Schema.** Given an authenticated user, then 200 with, for each `ApplicationRecord` subclass
the user `can? :read` (class level), its column names and types except `*_id`, its `has_many`,
`has_one`, `belongs_to` associations to ApplicationRecord models, and its `json_attrs[:methods]`;
column names include secret-named ones (`ldap_servers.admin_password`, `used_tokens.token`), never
values. With only `can :read, PushSubscriber, user_id:`, only `push_subscribers` is listed.

**MDA-103 DSL.** Given an authenticated user, then each readable model's resolved `json_attrs`
(`{"except":[],"methods":["assets_paths","rich_content_html"]}` for a default-only model).

**MDA-104 Settings.** Given an authenticated admin, then 200 `{ns => {key => raw}}` for every
`ThecoreSettings::Setting`, a Secret setting's value `null`.

**MDA-140 Settings for a non-admin.** Given an authenticated non-admin, then 200 with every namespace
except those holding at least one Secret key (`smtp`, `sql`, `vapid`, the SMB shares...): those are a
connection's credentials. Fixed in 3.26.0 ([#40](https://github.com/gabrieletassoni/model_driven_api/issues/40)): before it, every user got
`smtp.user_name`, `address`, `port` and the other connection values.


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
(myapp, myshop_models, mystore, tracker, spot ATOMs, print, zpl, connector-example-erp);
thecore_backend_commons adds `methods: [:assets_paths, :rich_content_html]` to every model and
`TimeZoneAware` `*_server_tz`/`*_record_tz`; thecore-example-overrides' User
`except: [:encrypted_access_token, :access_token, :access_token_digest]`; thecore_auth_commons'
`LdapServer` (`write_only_attributes`, its own `ransackable_attributes`); mystore `Plant`
`include: [:users]` with no `only:`; the ACME host's `test/integration/hidden_secrets_test.rb` and
`json_attrs_*_test.rb`; every frontend reading fields through `a[...]`.

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-105 | host contract | confirmed | `test/initializers/default_json_attrs_test.rb` |
| MDA-106 | host contract | confirmed | `test/requests/api/serialization_test.rb` |
| MDA-107 | host contract | confirmed | `test/requests/api/v2/json_attrs_param_test.rb` |
| MDA-108 | security | confirmed | `test/lib/api/hidden_secrets_test.rb` |
| MDA-109 | security | confirmed | `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-110 | security | confirmed | `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-111 | security | confirmed | `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-112 | security | confirmed | `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-113 | security | confirmed | `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-114 | other | confirmed | `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-115 | security | confirmed | `test/lib/api/v2/request_json_attrs_test.rb` |
| MDA-116 | security | confirmed | `test/requests/api/serialization_test.rb` |
| MDA-117 | security | confirmed | `test/requests/api/serialization_test.rb` |
| MDA-118 | security | confirmed | `test/requests/api/serialization_test.rb` |
| MDA-119 | security | confirmed | `test/requests/api/hidden_secrets_test.rb` |
| MDA-120 | security | confirmed | `test/requests/api/serialization_test.rb` |
| MDA-121 | other | confirmed | `test/lib/api/v3/serializer_factory_test.rb` |
| MDA-122 | other | confirmed | `test/lib/api/v3/serializer_factory_test.rb` |
| MDA-123 | security | confirmed | `test/requests/api/hidden_secrets_test.rb` |
| MDA-124 | other | confirmed | `test/initializers/auto_include_json_test.rb` |
| MDA-125 | other | confirmed | `test/requests/api/serialization_test.rb` |

**MDA-105 Default shape.** Given an `ApplicationRecord` subclass with no concern (e.g. `RoleUser`), then
`json_attrs == {except: []}` as its own class method (every column, no methods, no includes; then
thecore_backend_commons' methods); abstract classes get none; an explicit concern included later
overrides or merges on top.

**MDA-106 The gem's own model shapes.** `User`: `except: [:lock_version, :updated_at]`,
`include: [:roles]`, `has_many :used_tokens, dependent: :destroy`; `Role`:
`except: [:lock_version, :created_at, :updated_at]`, `include: [users: {only: [:id]}]`;
`PushSubscriber`: `except: [:p256dh, :auth]`, `include: {user: {only: [:id, :email, :name, :surname]}}`
and `write_only_attributes` `[:p256dh, :auth]` (3.25.0, [#24](https://github.com/gabrieletassoni/model_driven_api/issues/24)); `PushMessage`:
`include: {sender: {only: [:id, :email, :name, :surname]}}` (merged with `smart_merge`, arrays
extended).

**MDA-107 Which options apply (v2).** `a` (or `json_attrs`, which wins) from the request, else the
action's `@json_attrs`, else the model's `json_attrs`, else `{}`. `a=id` or `a[]=id` (not a hash) →
400 `{"error":"The a parameter must be a hash, e.g. a[only][]=id"}` on index, show, create,
update/patch and every custom action (v2 and v3), before anything is saved; a plain destroy ignores
it.

**MDA-108 Hidden secrets.** `Api::HiddenSecrets.for(model)` is: every column whose name matches
`passw secret token _key crypt salt certificate otp ssn cvv cvc` (default-deny by name, as the
thecore_raw grants), plus the columns matching those names or the host's `filter_parameters` that the
model already hides (left out of `Model.new.serializable_hash`, in `json_attrs[:except]`), minus the
names the model declares readable (`self.api_readable_secrets`), plus every `write_only_attributes`
name: for the Dummy `User` `["encrypted_password", "reset_password_token", ...]`, not
`sign_in_count`; for `UsedToken` `["token"]`. `email` is never a secret by name. Memoized per class. A
model whose `new` raises gets its by-name, `except` and write-only names (warning logged). Fixed in
3.25.0 ([#24](https://github.com/gabrieletassoni/model_driven_api/issues/24)): before it, a secret-named column the model didn't hide stayed readable.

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

**MDA-116 Secret-named columns are hidden in every answer.** Given `ALLOW_MULTISESSIONS="false"` and
`UsedToken` rows, then `GET /api/v2/used_tokens` answers them without `token` (v2 CRUD answers add the
model's hidden secrets to `except`), `GET /api/v2/users?a[include][]=used_tokens&a[only][]=id`
answers the tokens without `token`, and `q[used_tokens_token_start]=eyJ` is ignored (every user
counted). `PushSubscriber`'s `auth`/`p256dh` are write-only (MDA-076). On Labs (2026-12-13) the
columns this newly hides are `UsedToken.token`, `OtpChallenge.otp_digest`, `LdapServer.ca_certificate`
and tracker `Interface.password`; no frontend reads them. A custom action's body is not touched (its
keys are its own). Fixed in 3.25.0 ([#24](https://github.com/gabrieletassoni/model_driven_api/issues/24)): before it, live JWTs of other users were readable
through `a[include]`, Ransack and the CRUD endpoint.

**MDA-117 Ransack through an association to a model outside ApplicationRecord.** Given
`q[rich_text_rich_content_body_cont]=a` on `/api/v2/roles` (Action Text, or Active Storage
attachments), then the condition is ignored like any non-searchable one (MDA-032):
`ransackable_associations` lists only non-polymorphic associations to `ApplicationRecord` models
(`role_users`, `users`). Fixed in 3.25.0 ([#24](https://github.com/gabrieletassoni/model_driven_api/issues/24)): before it, Ransack raised its allowlist
error, a 500 with that text.

**MDA-118 Ransackable lists.** `ransackable_attributes` = columns + ransackers − hidden secrets;
`ransackable_associations` = every association + ransackers. A model overriding
`ransackable_attributes` (LdapServer) must leave the secrets out itself; v3 `filter` checks the same
list, v3 `sort` `ransortable_attributes` ∩ columns.

**MDA-119 Hidden secrets are not ransackable.** `q[encrypted_password_start]`, `q[s]=encrypted_password
asc`, v3 `filter[encrypted_password]` and `sort=encrypted_password` are ignored; every other column
stays filterable; `write_only_attributes` are kept out even without the model's own override.

**MDA-120 `json_attrs` read errors.** Given a model whose `json_attrs` raises, then `{}` is used and
the error is logged at warn level (`[model_driven_api] Role.json_attrs failed (RuntimeError: ...)`).
Fixed in 3.25.0 ([#24](https://github.com/gabrieletassoni/model_driven_api/issues/24)): before it, silently.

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


## Error answers

`ApiExceptionManagement` (`lib/concerns/api_exception_management.rb`), included by every controller
of the gem (and so by myapp's Gantt controllers): the `rescue_from` map, registered in every
environment but development (MDA-126), and the helpers `api_error`, `unauthenticated!`, `unauthorized!`,
`not_found!`, `invalid!`, `not_unique!`, `stale!`, `endpoint_invalid!`, `unparsable_body!`, `fivehundred!`, which actions
also call directly in every environment. Callers: every frontend reads `{"error": ...}`; Bancolini's
test environment maps `AuthenticateUser::AccessDenied` to 401 itself (`config/environments/test.rb:86`).

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-126 | host contract | confirmed | `test/requests/api/error_answers_test.rb` |
| MDA-127 | host contract | confirmed | `test/requests/api/error_answers_test.rb` |
| MDA-128 | security | confirmed | `test/requests/api/error_answers_test.rb` |
| MDA-129 | other | confirmed | `test/requests/api/error_answers_test.rb` |
| MDA-138 | host contract | confirmed | `test/requests/api/error_answers_test.rb` |

**MDA-126 Every environment but development.** Given `RAILS_ENV` other than development (test and
production), then the `rescue_from` map answers (MDA-127); in development no handler is registered
and Rails' error page shows the exception. The `StandardError` catch-all is declared first, so the
specific handlers win. Fixed in 3.25.0 ([#25](https://github.com/gabrieletassoni/model_driven_api/issues/25)):
before it, the handlers existed only in production and tests saw raised exceptions.

**MDA-127 The map.** `CanCan::AccessDenied` → 403 `{"error":"You are not authorized to access this
page."}`; `AuthenticateUser::AccessDenied` → 401 `{"error":"AuthenticationError"}` with
`WWW-Authenticate: Token realm=Application`; `ActionController::RoutingError` and
`ActiveRecord::RecordNotFound` → 404 with the message (a bare `StandardError`, as for an unknown model,
→ `{"error":"Not found"}`); `RecordInvalid` and `RecordNotDestroyed` → 422 with
`errors.full_messages.join(", ")`; `RecordNotUnique` → 422 `{"error":"A record with the same unique
values already exists"}` and `InvalidForeignKey` → 422 `{"error":"The record is still referenced"}`
(database messages only logged); `StaleObjectError` → 409 with the message; `EndpointValidationError`
→ 501 with the message; `ForbiddenAttributesError` and anything else (`NoMethodError` included, never
mapped to 404) → 500 (MDA-128). Fixed in 3.25.0 ([#25](https://github.com/gabrieletassoni/model_driven_api/issues/25)):
before it, a foreign-key violation was a 500 with PostgreSQL's text and `not_found!` without a
message answered `{"error":"StandardError"}`.

**MDA-128 The 500 answer is generic.** Given an unexpected exception (e.g. `role[bogus]` on create,
`ActiveModel::UnknownAttributeError`), then 500 `{"error":"Internal server error","request_id":"<the
request's X-Request-Id>"}`, and the exception's class and message are logged at error level with that
request id. Fixed in 3.25.0 ([#25](https://github.com/gabrieletassoni/model_driven_api/issues/25)):
before it, the 500 carried `exception.message` (tables, constraints, SQL, code).

**MDA-129 `api_error` bodies.** `api_error(status:, errors:)` renders `{"error": <string>}`: an
`ActiveModel::Errors` as `full_messages.join(", ")`, an array joined with `", "`, anything else as
given; blank errors → `head status` with no body.

**MDA-138 A body that can't be parsed is a 400.** Given a request whose JSON body Rails can't parse
(malformed JSON such as `{"role":{"name":"a",`, or a duplicate key such as two `email` under `auth`,
refused by json 3), then 400 `{"error":"The request body is not valid JSON"}`, the parser's message
only logged, and a login with such a body issues no `Token`. Fixed in 3.25.1: in 3.25.0 the
catch-all answered 500 (before 3.25.0 Rails' own handling answered 400 outside production).


## Boot-time invariants and host-wide configuration

What the engine imposes on every host at boot: `lib/model_driven_api.rb` (explicit requires,
`ModelDrivenApi.enforce_utc!`, `app_version`, `smart_merge`), `lib/model_driven_api/engine.rb`
(`register_json_api_mime_type`, `enforce_utc_time_zone`, `register_jwt_decoder` (its own seam),
`append_migrations`, `model_driven_api.model_concerns` (includes the concerns into `ApplicationRecord`,
`User`, `Role`, `PushSubscriber`, `PushMessage`), the raw/sql boot report), `lib/model_driven_api/current.rb`,
and the initializers `default_json_attrs_registration.rb`, `request_json_attrs.rb`,
`auto_include_json.rb`, `cors_api_thecore.rb`, `wrap_parameters.rb`, `time_with_zone.rb` (comment
only). Callers: every host boots it; no host calls `enforce_utc!` or sets a non-UTC
`config.time_zone` (commented out everywhere; the deploy zone is the `main.time_zone` setting).

| id | risk | status | test |
| --- | --- | --- | --- |
| MDA-130 | host contract | confirmed | `test/initializers/utc_time_zone_test.rb` |
| MDA-131 | host contract | confirmed | `test/initializers/utc_time_zone_test.rb` |
| MDA-132 | host contract | confirmed | `test/initializers/boot_and_host_config_test.rb` |
| MDA-133 | host contract | confirmed | `test/initializers/boot_and_host_config_test.rb` |
| MDA-134 | security | confirmed | `test/initializers/boot_and_host_config_test.rb`, `test/initializers/cors_active_storage_test.rb` |
| MDA-135 | host contract | confirmed | `test/initializers/boot_and_host_config_test.rb` |
| MDA-136 | host contract | confirmed | `test/lib/self_contained_require_test.rb` |
| MDA-137 | host contract | confirmed | `test/initializers/boot_and_host_config_test.rb` |
| MDA-143 | security | confirmed | `test/initializers/concerns_reload_test.rb` |
| MDA-161 | security | confirmed | `test/initializers/session_mode_boot_test.rb` |
| MDA-162 | security | confirmed | `test/initializers/session_mode_boot_test.rb` |

**MDA-130 UTC only.** Given `config.time_zone` other than `UTC`/`Etc/UTC`, or
`config.active_record.default_timezone` other than unset/`:utc`, then boot fails with `ArgumentError`
(`model_driven_api requires config.time_zone to be UTC (got "Rome")...`).

**MDA-131 Datetimes in JSON.** A plain datetime renders as `...Z`; a value converted with
`in_time_zone(zone)` keeps its offset (no global `as_json` override).

**MDA-132 Migrations and MIME.** In a host (root ≠ the engine's), the gem's migrations are appended to
the host's (`used_tokens`, the raw grants); `application/vnd.api+json` is registered as `:json_api`
and parsed as JSON.

**MDA-133 Concerns at boot.** From `to_prepare` (before eager load), `ApplicationRecord` gets the Ransack lists,
`User`/`Role`/`PushSubscriber`/`PushMessage` their concerns (MDA-106); every `ApplicationRecord`
subclass gets the default `json_attrs` as it is defined (`to_prepare`, before eager load).

**MDA-134 CORS for the API paths.** Every host request passes `Rack::Cors` inserted first, with one
rule for `/api/*`, `/cable` and `/rails/active_storage/*` (under `RAILS_RELATIVE_URL_ROOT`), plus
`<prefix>/blobs/*`, `<prefix>/disk/*` and `<prefix>/representations/*` for the host's
`config.active_storage.routes_prefix` as its config initializers leave it (thecore_backend_commons sets
it to `RAILS_RELATIVE_URL_ROOT`: `/` or `""` give `/blobs/*`, `/disk/*`, `/representations/*`; unset or
`/rails/active_storage` add nothing; `ModelDrivenApi.cors_paths`). The MyApp frontends `fetch()`
Active Storage blobs cross-origin: given a blob, `GET /blobs/redirect/<signed_id>/report.pdf` with
`Origin: https://fe.example.com` answers 302 with `Access-Control-Allow-Origin: https://fe.example.com`,
and the `/disk/...` file it redirects to answers 200 with the same CORS headers (the same with the
default prefix under `/rails/active_storage/`). Origins come from `CORS_ORIGINS` (comma-separated
exact origins, read on each request; unset, blank or `*`: any origin), the allowed origin echoed in
`Access-Control-Allow-Origin`, methods GET POST PUT PATCH DELETE OPTIONS HEAD, the request headers
`accept app authorization cache-control client-security-token content-type dnt enc-data
if-modified-since keep-alive lang origin session-id token user-agent user-data x-requested-with`,
exposed `authorization content-length token`, `max_age` 600, no credentials; other paths
(`/users/sign_in`) get no CORS headers. Boot prints nothing. Fixed in 3.25.0 ([#26](https://github.com/gabrieletassoni/model_driven_api/issues/26)): before
it, any origin on every path of the host (`*`), and boot printed `Loading CORS`. Fixed in 3.25.2
([#38](https://github.com/gabrieletassoni/model_driven_api/issues/38)): before it, the Active Storage
rule was only `/rails/active_storage/*`, so with the SPOT prefix `/` the blob redirect and the disk file
got no CORS headers from the backend.

**MDA-135 Global behaviour for the host's code.** `wrap_parameters format: [:json]` for every host
controller; `ActiveModel::Serialization#serializable_hash` prepended (MDA-113) and `AutoIncludeJson`
prepended to every `ActiveRecord::Base` and `Relation` (MDA-124), RailsAdmin and host code included.

**MDA-136 Self-contained require.** `require "model_driven_api"` in a fresh process defines `JSONAPI::Serializer`,
`Pagy`, `Kaminari`, `Ransack`, `SimpleCommand`, `JWT`, `ThecoreAuthCommons`, `PgQuery`, `PG` and
`HttpAcceptLanguage`, without the host's Gemfile listing them.

**MDA-137 Per-request state.** `ModelDrivenApi::Current.dropped_json_attrs` is reset after every
request (Active Support CurrentAttributes).

**MDA-143 The concerns survive a code reload.** Given development with reloading, when
`Rails.application.reloader.reload!` rebuilds `ApplicationRecord`, `User`, `Role`, `PushSubscriber` and
`PushMessage`, then each includes its concern again and the four models' `json_attrs` are the same as at
boot (`to_prepare`, after every gem's default modules). Fixed in 3.26.2
([#42](https://github.com/gabrieletassoni/model_driven_api/issues/42)): before it, until the server
restarted, they had only the default `json_attrs`, so `PushSubscriber` answered `p256dh` and `auth`.

**MDA-161 The Session mode at boot.** Given `THECORE_SESSION_MODE` other than unset, blank, `legacy` or
`cookie` (`Cookie`), or `cookie` with `CORS_ORIGINS` missing, blank or with a `*` anywhere
(`https://*.example.com`), then boot fails with `ArgumentError` naming the variable. Legacy mode boots with any
`CORS_ORIGINS`.

**MDA-162 CORS in cookie mode.** As MDA-134, and for the listed origins `Access-Control-Allow-Credentials:
true` and the request header `X-Thecore-CSRF`; others get no CORS headers. In legacy mode neither is allowed.


## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (model_driven_api#9, 2026-12-07) per thecore ADR 0014, re-checked in the full audit
draft (2026-12-13).

| guard | seam | kind | action |
| --- | --- | --- | --- |
| thecore_backend_commons' `ThecoreBackendCommons.jwt_decoder` (its old `defined?(::JsonWebToken)` probe) | WebSocket JWT decoder registration | B | this gem fills the extension point: `lib/model_driven_api/engine.rb` initializer `register_jwt_decoder` sets `JsonWebToken.decode` (3.21.1, released as a pair with thecore_backend_commons 3.17.0); tested in `test/channels/application_cable/connection_test.rb` |
| `lib/safe_sql_executor.rb:219` `defined?(::IntegrationLog)` | raw/sql | C | host contract: the host's `IntegrationLog` with `create!(severity:, description:, data:)` (MyApp ACME' model, the only host defining it); stub in `test/dummy/app/models/integration_log.rb`, present and absent cases tested in `test/requests/api/raw_sql_test.rb` (MDA-091) |
| `app/controllers/api/v2/application_controller.rb:211` `"Authorize#{header}".constantize` for each `Settings.ns(:security).allowed_authorization_headers` | Authentication and JWT | C | host contract: each header named in the setting needs an `Authorize<Header>` command class (`.call(request)`, a SimpleCommand) provided by the host or a downstream ATOM (thecore-example-overrides' `AuthorizeMachine2Machine`); the setting is empty by default (MDA-019). No Dummy stub yet: the present case is untested here |
| `respond_to?(:json_attrs)`, `respond_to?(:creation_key)`, `respond_to?(:write_only_attributes)` on the requested model | API v2 CRUD, Serialization options | C | host contract: the class-level DSL a host model may declare (`json_attrs`, `creation_key`; `write_only_attributes` from thecore_auth_commons); absent means the defaults |
| thecore_auth_commons' `LdapServer.ransackable_attributes` (`defined?(super)`, its Optional integration with Ransack) | Serialization options and hidden secrets | A | decided here: the rule already lives in this gem, which loads Ransack. `ModelDrivenApiApplicationRecord.ransackable_attributes` drops `Api::HiddenSecrets.for(model)`, which includes every `write_only_attributes` name, so `admin_password` is not ransackable without thecore_auth_commons' override (tested on a model declaring only `write_only_attributes`, `test/lib/api/hidden_secrets_test.rb`). thecore_auth_commons can delete its override in its next release with no pairing: it does not depend on this gem, and without Ransack nothing calls `ransackable_attributes` |
| `Api::SubjectSession.finder` nil check (`enabled?`, `lib/api/subject_session.rb:242`) | Custom actions and subject sessions | C | not a constant guard but a host-filled extension point (ADR 0007): myshop-globex sets it; the Dummy app fills it with `test/support/subject_session_probe.rb`, and both set and unset cases are tested (MDA-066, MDA-068) |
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

`PG::Result::PG_DIAG_SQLSTATE` (`lib/safe_sql_executor.rb`, the `pg` gem) was used with no guard while
`pg` sat only in the Gemfile: `pg` is declared in the gemspec and required by the executor since
3.25.0 (#22), so it is in the closure.
