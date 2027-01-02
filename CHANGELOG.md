## [Unreleased]

### Security
- Only the route, or `?do=`, names a Custom Action (MDA-165..167). Until now `action_name` and `ctrl` sent as
  plain parameters were trusted on any path: naming a public action skipped authentication, naming any action
  skipped the permission check of `show` and `destroy`, and `?do=` on a public action's path ran another action
  of that endpoint without credentials. With `?do=` a User could also run a subject action under a subject id of
  their choosing: it now needs the subject's token. **Update every installation.**

### Added
- Cookie mode, first step ([#57](https://github.com/gabrieletassoni/model_driven_api/issues/57), ADR 0009,
  MDA-156..164): with `THECORE_SESSION_MODE=cookie` a browser signs in with email and password and works
  through an `HttpOnly` cookie (`__Host-thecore_session`) that every authenticated answer renews; neither the
  login nor an authenticated answer gives a browser the `Token` header. Writes with the cookie need an `Origin` listed in `CORS_ORIGINS`
  and the header `X-Thecore-CSRF: 1`, Custom Actions the header with any method: 403 otherwise. CORS allows
  credentials and that header in this mode only. The boot fails on an unknown mode, and in cookie mode when
  `CORS_ORIGINS` is missing, blank or contains `*`. Nothing changes with the variable unset or `legacy`, nor
  for clients that are not browsers. Logout, the Users' OAuth sign-in and subject sessions in cookie mode
  are the next steps.

## [3.29.1] - 2026-12-31

### Fixed
- A host with no `secret_key_base` in its credentials and no `SECRET_KEY_BASE` answered 500 to every login in
  development and test ([#52](https://github.com/gabrieletassoni/model_driven_api/issues/52), MDA-014): tokens are
  now signed with Rails' own `secret_key_base` there. Nothing changes where a key is set.

## [3.29.0] - 2026-12-30

### Added
- OAuth sign-in for non-User subjects, third and last step ([#47](https://github.com/gabrieletassoni/model_driven_api/issues/47),
  ADR 0008, MDA-153..155): the start, `GET /api/v2/auth/subject/:provider?challenge=`, where an app on another
  origin navigates with its PKCE challenge (S256). A page of the backend sends OmniAuth the POST with the CSRF
  token it wants; a provider not configured, or a challenge missing or malformed, goes back to the app as
  `provider_error`. Nothing changes without `SUBJECT_OAUTH_RETURN_URL`.

### Changed
- Needs thecore_auth_commons 3.21 (`prompt=select_account` for Entra ID too) and omniauth-rails_csrf_protection
  2.x, which until now a host got from thecore_ui_commons: OmniAuth's start checks Rails' CSRF token in a host
  without that gem too.

## [3.28.0] - 2026-12-30

### Added
- OAuth sign-in for non-User subjects, second step ([#47](https://github.com/gabrieletassoni/model_driven_api/issues/47),
  ADR 0008, MDA-147, MDA-150..152): an accepted subject goes back to the app with a one-time login code
  (`?code=`, 60 seconds, bound to the challenge the browser started with), and the host's subject login
  action exchanges it with `Api::SubjectLoginCode.redeem(code:, verifier:)`. New table `subject_login_codes`
  (migration), closed to CRUD, OpenAPI and `raw/sql`. The start that leaves the challenge is the next step:
  until then an accepted sign-in still ends in `provider_error`.

## [3.27.1] - 2026-12-30

### Security
- The subjects' OAuth callback has Rails' forgery protection (MDA-145, CodeQL `rb/csrf-protection-not-enabled`):
  a POST without the session's token ends in `provider_error` and never reaches the host's rule. The
  provider's return is a GET, protected by OmniAuth's state, and does not change.

## [3.27.0] - 2026-12-30

### Added
- OAuth sign-in for non-User subjects, first step ([#47](https://github.com/gabrieletassoni/model_driven_api/issues/47),
  ADR 0008, MDA-144..149): the provider's callback on `/auth/subject/:provider/callback`, the host's rule
  (`Api::SubjectSession.oauth_resolver`), refusals and failures sent back to the app. Off unless
  `SUBJECT_OAUTH_RETURN_URL` is set. It opens no session yet: an accepted sign-in ends in `provider_error`
  until the one-time login code is there. The Users' OAuth sign-in does not change.

### Changed
- Needs thecore_auth_commons 3.20 (`ThecoreAuthCommons.oauth_providers`).

## [3.26.3] - 2026-12-30

### Security
- `raw/sql` with the opt-in `RAW_SQL_ENFORCE=false`: the rerun of a rejected query takes only `SELECT`
  statements (MDA-090). Installations with the default (`true`) are not affected.

### Changed
- The gemspec pins the Thecore ATOMs only as `~> MAJOR.MINOR`, the one form the ATOM CI line's pin check accepts (thecore#54).

## [3.26.2] - 2026-12-23

### Fixed
- After a development code reload `ApplicationRecord`, `User`, `Role`, `PushSubscriber` and `PushMessage`
  keep this gem's concerns (MDA-143, [#42](https://github.com/gabrieletassoni/model_driven_api/issues/42)):
  before, they lost them until the server restarted (default `json_attrs`, no Ransack lists, and
  `PushSubscriber` answered `p256dh` and `auth`). They are included from `to_prepare`, by the engine
  initializer `model_driven_api.model_concerns`; the result at boot is the same as before. Test and
  production never reload.

### Documentation
- README, OAuth: Entra ID and Google are registered as web applications with the backend's
  `/auth/:provider/callback` as redirect URI (the README said SPA and frontend JavaScript origins,
  left from the token exchange removed in 3.15.0); the callback is routed straight to the
  controller, not redirected; full steps in thecore's AUTHENTICATION.md (private ticket 7688).

## [3.26.1] - 2026-12-22

### Fixed
- `RawSqlGrants.apply!` (and `rails thecore:db:raw_grants`) no longer fails when several sessions run it
  at once on a cluster without the `thecore_raw` role, as Rails' parallel test workers do on a fresh CI
  database (MDA-142, [#37](https://github.com/gabrieletassoni/model_driven_api/issues/37)): sessions of
  one database take turns on an advisory lock, `CREATE ROLE` tolerates the unique violation of a
  concurrent create in another database, and `ALTER ROLE` runs only when an attribute is wrong. Hosts
  can drop their retry around it.

## [3.26.0] - 2026-12-15

### Fixed
- The login email is stripped and downcased before the user lookup, which is case-insensitive on the
  stored column too (MDA-139, [#39](https://github.com/gabrieletassoni/model_driven_api/issues/39)): `POST authenticate` with
  `USER@EXAMPLE.COM` or `" user@example.com "` and the right password answers 200 again instead of
  401, so it no longer counts towards thecore_auth_commons' per-IP failed-login limit.
- `info/settings` gives a non-admin no namespace that holds a Secret key (`smtp`, `sql`, `oracle`,
  `gaweb`, `smb`, the `*_share` ones, `vapid`): those are a connection's credentials (MDA-140,
  [#40](https://github.com/gabrieletassoni/model_driven_api/issues/40)). An admin still gets every namespace, Secret values null. The frontends
  read only `track` and `schedules`; the VAPID public key keeps its own public endpoint.

### Added
- Update (v2 `PUT`/`PATCH`, v3 `PATCH`, `update_multi`) authorizes each attribute it changes, and
  each non-column key (association ids, nested attributes) before assigning it, so CanCanCan
  attribute-level rules are enforced; `update_multi` saves record by record in one transaction (MDA-141,
  [#41](https://github.com/gabrieletassoni/model_driven_api/issues/41)). Rules without attributes allow every attribute, as before.
  Pair of thecore_auth_commons' self-editable User attributes (thecore_auth_commons#57).

## [3.25.2] - 2026-12-14

### Fixed
- CORS now covers Active Storage under the host's `config.active_storage.routes_prefix` (MDA-134,
  [#38](https://github.com/gabrieletassoni/model_driven_api/issues/38)): `<prefix>/blobs/*`,
  `<prefix>/disk/*` and `<prefix>/representations/*` are added to `/api/*`, `/cable` and
  `/rails/active_storage/*` (kept). thecore_backend_commons sets the prefix to `RAILS_RELATIVE_URL_ROOT`
  (`/` on SPOT installations), so the blobs the MyApp planner and maintenance frontends `fetch()` live
  at `/blobs/redirect/...` and `/disk/...`, which until now got CORS headers only from the nginx in
  front of the backend. Both the 302 redirect and the disk file answer with the CORS headers. The
  paths are read when Rails builds the middleware stack, after every config initializer
  (`ModelDrivenApi.cors_paths`). With this, the backend can be CORS's single owner and nginx no longer
  needs a CORS block.

## [3.25.1] - 2026-12-13

### Fixed
- A request body that can't be parsed (malformed JSON, or a duplicate key refused by json 3) answers
  400 `{"error":"The request body is not valid JSON"}` (MDA-138). In 3.25.0, with the error handlers
  now active in every environment but development, the `StandardError` catch-all turned it into a 500.
- Single session: a new token's `used_tokens` row is saved once (MDA-016). 3.25.0 saved it twice, so
  a host broadcasting record changes announced every issued token as a create and an update.

Found by the MyApp ACME host suite while updating it to 3.25.0.

## [3.25.0] - 2026-12-13

Phase B of the ATOM test standard (gabrieletassoni/thecore#43): the behaviour inventory is confirmed
(137 entries, every one covered by a test named after it), and the maintainer's decisions of 2026-12-13
are implemented. Checked first against every frontend and machine client on Bancolini's GitLab
(read-only survey) so that their calls keep working; the frontend developer documentation is
thecore's `docs/REST_API.md`.

### Changed: what a frontend or a host may notice
- **A user's JWT is accepted only as `Authorization: Bearer <jwt>`** (#16): a bare token or another
  scheme answers 401. Machine tokens (`AuthorizeMachine2Machine`, any `allowed_authorization_headers`
  command) are not affected.
- **Login** (#15): a body without the `auth` hash answers 400 `auth[email] and auth[password] are
  required` (was a 500); a token without `exp` and the token of a deleted user answer 401 (the latter
  was a 404); a non-integer `SESSION_TIMEOUT_IN_MINUTES` falls back to 31 with a warning;
  `allowed_authorization_headers` names are stripped and an unknown one is skipped (was a 500 on
  every request).
- **Single session** (`ALLOW_MULTISESSIONS=false`, #10): the login's own token works (it answered
  401); one live token per session, renewals retire the token used, old rows pruned.
- **OAuth callback** (#13): matches provider and uid with the web callback's provider names
  (thecore_auth_commons >= 3.16.0, now the gemspec floor) and answers the login's body; one token in
  single session (was a 422).
- **Errors** (#25): the handlers answer in every environment but development; a 500 is
  `{"error":"Internal server error","request_id":...}` (the message only logged); a foreign-key
  violation is 422 `The record is still referenced`; `not_found!` without a message answers
  `Not found` (an unknown model answered `StandardError`).
- **v2 CRUD** (#17, #18): create without the singular or plural model key answers 400 (it saved an
  empty record); `id` and `updated_at` are ignored in bodies (`created_at` stays writable, MyShop FE
  writes it); create authorizes the built record and update re-authorizes after the change, so an
  ability's conditions hold for what is written; `update_multi`/`destroy_multi` need `ids` (400) and
  take at most 200; `destroy_multi` works (it always answered 500), in one transaction; the index
  count is one SQL `COUNT`; ignored Ransack keys are logged.
- **Users** (#18): one self-guard for v2 and v3: no own `admin`, `locked`, `role_ids`/`roles` or
  hidden secret column (403), no self-delete (403); the password only through
  `password`/`password_confirmation`; a body without `user` is fine (was a 500).
- **v3** (#19): `filter` not a hash, a bad `page[number]`/`page[size]` and an unknown `include` answer
  400 naming the parameter (were 500s); `page[size]` capped at `MODEL_DRIVEN_API_MAX_PAGE_SIZE`
  (default 1000); a page past the last is empty; PUT documented as an alias of PATCH; default
  attributes as v2 (no Devise sign-in tracking).
- **Custom actions** (#20): an unknown action answers 404 (was 500); only methods the endpoint class,
  an endpoint superclass or an included module defines are actions; a public action never receives a
  client's `current_user_id`; `?do=<action>-<token>` dispatches `<action>` again (RFID readers);
  actions also receive `params[:request_id]`; new setting **`security.authorize_custom_actions`**
  (default **off**): on, every non-public, non-subject custom action needs `can :<action>` on the
  record or model; `validate_request` and the shipped `Endpoints::TestApi`/`TestApi` are removed.
- **Push** (#21, #24): `send_push` needs `can :create, PushMessage`, `broadcast_push` needs
  `can :broadcast_push, PushMessage` (hosts grant them where their frontends push); the sender is
  always the caller; only the recipient may `acknowledge` (404 otherwise); a failure answers
  `Push could not be sent`; `p256dh`/`auth` are write-only.
- **raw/sql** (#22): under reduced protection every query answers `protection_reduced` unless
  `RAW_SQL_ALLOW_REDUCED=true`; `RAW_SQL_ENFORCE=false` never reruns `not_permitted`, reruns as
  `thecore_raw` when protected and answers the enforced error bodies; `pg` is in the gemspec.
- **info** (#23): `openapi`/`swagger` need a JWT or a signed-in Devise session (`version` stays
  public); an unavailable `translations` locale answers `it` (was a 500).
- **Serialization** (#24): every column named like a secret is API-hidden unless the model lists it
  in `api_readable_secrets` (newly hidden on Labs: `UsedToken.token`, `OtpChallenge.otp_digest`,
  `LdapServer.ca_certificate`, tracker `Interface.password`); v2 CRUD answers leave hidden secrets
  out; only associations to ApplicationRecord models are ransackable; a failing `json_attrs` is
  logged.
- **CORS** (#26): origins from `CORS_ORIGINS` (comma list; unset = any, as before), only on `/api/*`,
  `/cable` and `/rails/active_storage/*`; the allowed origin is echoed; no `Loading CORS` at boot.

### Development
- Every inventory entry has an id-named test (coverage tickets #27-#36); 438 tests. Coverage floor
  raised to line 97.0 / branch 83.0 (measured 97.43 / 83.10; it was 94.0 / 75.5).
- Dummy app: `AuthorizeDummyMachine` (stub of an `Authorize<Header>` command), the sample endpoint
  `Endpoints::RoleUser#ping`, Devise-like `password=` on its `User`.
- `AuthorizeApiRequest#inspect` no longer carries the request headers (the debug log printed the JWT).

## [3.24.1] - 2026-12-13

### Changed
- **The gemspec declares `http_accept_language`** (`~> 2.1`, model_driven_api#14) and `lib/model_driven_api.rb` requires it: `Api::V2::ApplicationController` includes `HttpAcceptLanguage::AutoLocale`, and the library came only through thecore_backend_commons, which stops bringing it (its BC-079, thecore_backend_commons#33). Nothing changes for hosts: the API still answers in the client's `Accept-Language`.

### Development
- Tests: `Accept-Language: it` / `en` choose the language of the answer (`test/requests/api/v2/accept_language_test.rb`); the gemspec test checks the dependency and the self-contained require test checks `HttpAcceptLanguage`.
- The Dummy schema is regenerated from the dependency chain (thecore_auth_commons 3.17's `ldap_servers.transport`/`ca_certificate`, `otp_challenges`, the Solid Queue/Cable tables): two LdapServer tests errored on the new `transport` callback.

## [3.24.0] - 2026-12-10

On the ATOM CI line `atom-ci/v3` (thecore spec #43, model_driven_api#9).

### Changed
- **Requires Rails 8.1** (`rails >= 8.1, < 8.2` in the gemspec, thecore ADR 0012): Rails 7.2 is no longer supported.
- The gemspec declares every runtime dependency it uses directly: `thecore_settings` (info/settings, VAPID key, security headers), `kaminari` (required at load), `ostruct`.
- `MIT-LICENSE` names the copyright holder.

### Removed
- `config/initializers/knock.rb`, a commented-out Knock setup (dead, thecore ADR 0014 kind D).

### Development
- CI is a thin caller of the ATOM CI line: rubocop on the shared base (offences of 2026-12-07, refreshed on 2026-12-10, frozen in `.rubocop_todo.yml`, blocking from now on; `standard` removed), minitest in the PostgreSQL Dummy app with a SimpleCov floor (`.coverage-floor.yml`), brakeman, bundler-audit, SBOM, licence gate (blocking). Publishing happens on the line, only when every job is green.
- RSpec replaced by minitest (`test/`, `rake test`): every spec converted one to one; FactoryBot replaced by `test/support/test_records.rb`. The Dummy app declares only this gem; its old `has_rich_text`/`rails_admin` macro stubs are gone (Action Text loads for real).
- `docs/BEHAVIOUR_INVENTORY.md`: empty Behaviour inventory with the Optional integrations classified (ADR 0014): JWT decoder registration (B), `IntegrationLog` as a host contract (C, Dummy stub, present and absent cases tested), `Authorize<Header>` commands and model DSL (C), thecore_auth_commons' `LdapServer` Ransack guard decided as kind A here (the rule already lives in this gem, tested on a model declaring only `write_only_attributes`).

## [3.23.0] - 2026-12-10

### Changed
- **A valid subject session is never answered 401** (model_driven_api#12, ADR 0007): a subject frontend reads 401 as an expired session and logs out, so one call to an action that does not exist yet ended a live session. Now, once the User authentication has refused a request that carries a valid subject token, the answer is 403 where the path serves Users (routed info endpoint, dispatchable custom action, concrete model CRUD) and 404 where it serves nothing; the token is not renewed. A missing, expired or forged token still gets 401, and User requests are unchanged.
- `Api::CustomActionDispatcher.action?(model, name)`: the dispatcher's own rule for "does this custom action exist" (`custom_action_<name>` class method or `Endpoints::<Model>` instance method), shared with the refusal above.

## [3.22.1] - 2026-12-09

### Changed
- **Subject sessions, one home** (model_driven_api#11, review of private ticket 6901; behaviour unchanged): the subject-session before_actions and controller methods live in the `ApiSubjectSessionRequests` concern (`lib/concerns/api_subject_session_requests.rb`), included by `Api::V2::ApplicationController` (so v3 too) above `authenticate_request`. The public, subject and subject login registries share one private `register`/`registered?` pair; `NonCrudEndpoints.subject_facing_action?` answers "subject action or subject login action".
- `endpoint_model_name` is computed once per request and loads `Endpoints::<Model>` with `safe_constantize` instead of a bare `rescue`: a missing endpoint class is still nil, but an error raised inside an existing endpoint file is no longer swallowed. `public_custom_action?` reuses it. Brakeman does not flag `safe_constantize`, so `config/brakeman.ignore` is empty.

### Fixed
- `NonCrudEndpoints#validate_request` loses the dead `nil if @definition.blank?` left by the lint autofix (it was a `return` followed only by comments: the method validated nothing before and still does not).

## [3.22.0] - 2026-12-09

### Added
- **Sessions for non-User API subjects** (model_driven_api#11, ADR 0007): a host lets a party that is not a `User` (an Employee, a customer, a supplier) call a few custom actions. `Api::SubjectSession` (configured by the host: `finder`, `id_param`, `key_purpose`, `info_actions`, `cors_allow_headers`) issues a JWT signed with a key derived for subject sessions alone, so it never authenticates as a User and a User's JWT never opens a subject's session. `NonCrudEndpoints.subject_action` answers 401 without a valid subject token, passes the subject id from the token only (a client value is dropped) and renews the token in `Token`; `subject_login_action` declares the public actions that start a session. An endpoint may set the `Token` response header through `params[:response_headers]` (nothing else; a client-sent value is dropped). Subject-facing answers carry `Access-Control-Allow-Headers`, refusals included; `info/ntp` also answers a subject session. Nothing changes for hosts that configure no subject.

### Development
- `lib/model_driven_api.rb` and `lib/non_crud_endpoints.rb` are linted (out of `.standard_todo.yml`).

## [3.21.1] - 2026-12-06

### Security
- **The WebSocket verifies JWTs with `JsonWebToken.decode`** (thecore_backend_commons#12, model_driven_api#9): the engine registers it as `ThecoreBackendCommons.jwt_decoder`, the extension point thecore_backend_commons 3.17.0 introduced in place of its `defined?(::JsonWebToken)` probe. Without it, a host on 3.17.0 verified WebSocket tokens with the default HS256 decoder, which skips the `UsedToken` single-session check (`ALLOW_MULTISESSIONS=false`) and refuses tokens signed with `SECRET_KEY_BASE_PREVIOUS` inside their window. Requires `thecore_backend_commons >= 3.17, < 4`.

### Development
- The Dummy app's `ApplicationCable::Connection`/`Channel` are real Action Cable classes and its schema has `action_text_rich_texts`: the thecore ATOMs now depend on the whole `rails` gem, so `rails/all` loads Action Text and Action Cable.

## [3.21.0] - 2026-12-05

### Security
- **CRUD authorization holds on the records, not only on the model** (private ticket 6517). CanCanCan ignores a rule's conditions when it authorizes a class, so with `can :manage, Thing, user_id: user.id` (mysensor) or `can :read, Todo, todo_assignees: { user_id: user.id }` (myapp) any authenticated user could read another user's record with v2 `show`, list every record with v2 and v3 `index`, and update or destroy any record with v2 `update_multi`/`destroy_multi`. Now `show` authorizes the record, `index` lists only `accessible_by(current_ability, :index)` (the v2 404-on-empty contract and the Ransack query apply on top), and the multi actions check every record before changing any. Abilities without conditions (the Role/Permission/Predicate ones, admins' `can :manage, :all`) match every record and see exactly what they saw before. v2 `find_record` no longer computes an unused `record_id`.


### Development
- Lint with `standard` (`bundle exec standardrb`), run by CI before the specs. Older offenses are frozen per file in `.standard_todo.yml`; the request-options and hidden-secrets files and specs are clean.

## [3.20.0] - 2026-11-26

### Security
- **A model's callbacks are never called through client serialization options** (private ticket 6314, ADR 0006): a `methods` name registered as a callback of the record's class (any chain: validation, save, create, update, destroy, commit, ...) is dropped and logged with reason `a callback`, at every include level, unless the model declares it in `json_attrs[:methods]`. Before, a public callback written in the host or a thecore gem ran read-only, and one whose side effect lives outside the database (Redis, mail, HTTP) was not stopped by the guard.

## [3.19.0] - 2026-11-26

### Security
- **A model's hidden secrets are never readable through the API** (private ticket 6313, ADR 0006): a column named like a secret that the model already hides (left out of its default `serializable_hash` as Devise does, listed in its `json_attrs[:except]`, or in `write_only_attributes`) is no longer served by v3, nor returned by v2 request options, nor filterable or sortable with Ransack (v2 `q`, v3 `filter`/`sort`). Before, v3 returned Devise's `encrypted_password` and Ransack filters on it narrowed the results. A secret-named column the model doesn't hide behaves as before.
- v3 `sort` only orders by fields the model lets Ransack sort by; other fields are ignored (before, any column, and an unknown one raised).

## [3.18.0] - 2026-11-26

### Security
- **Serialization options sent by the client (`a` / `json_attrs`, API v2 and custom actions) follow conventions** (private ticket 6285, ADR 0006). Before, they could call model methods with side effects and return attributes the model hides. Now `include` accepts only real associations; secrets a model hides by default (a hidden column named like a secret, e.g. Devise's `encrypted_password`) never come back; a `methods` name declared in the model's `json_attrs[:methods]` works as before; columns, associations and `<association>_ids` are plain reads; any other name must be a public method written in the host app or a thecore gem, not ending in `!`/`=`, without required arguments, and runs read-only. A refused name is dropped from the response and logged; the response stays 200. Options built by the code are unchanged.

## [3.17.0] - 2026-11-25

### Security
- **`GET /api/v2|v3/info/settings` no longer returns secrets** (private ticket 6084, host ADR 0046 point 10): a Secret setting (`ThecoreSettings::Setting.secret_key?`: `password`, `*_password`, `private_key`, `*_secret`, `*_token`, `api_key`, ...) keeps its key with a `null` value; every other setting is returned as before.
- **A model's `write_only_attributes` are never serialized by v3**: `Api::ResourceAttributeSet` (the attribute list of the JSON:API serializers, which read columns directly) leaves out whatever `model.write_only_attributes` returns, whatever `json_attrs` says. `LdapServer` declares `admin_password` (`GET /api/v3/ldap_servers/:id` returned it).
- Requires `thecore_auth_commons` >= 3.8.0: `LdapServer#admin_password` is never serialized nor ransackable (so `?a[only][]=admin_password` and `q[admin_password_start]` reveal nothing), and failed logins on `POST /api/vN/authenticate` count toward the per-IP limit (429 as JSON after 20 failures a minute, private ticket 6052).

## [3.16.0] - 2026-11-25

### Security
- **`raw/sql` runs as the database role `thecore_raw`, which cannot read secrets** (host ADR 0048, private ticket 6093). No access to `ldap_servers`, `thecore_settings`, `used_tokens`, `push_subscribers`, `action_mailbox_inbound_emails`, `integration_logs`, nor to any column named like a secret (`passw`, `secret`, `token`, `_key`, `crypt`, `salt`, `certificate`, `otp`, …), also through SQL hidden in a string (`query_to_xml`). `EXECUTE` on `set_config` and the other side-effect functions is revoked from `PUBLIC`. Such a query answers `not_permitted` (v2 400, v3 422). Views are readable only with `security_invoker` (others read as their superuser owner), materialized views not at all. A `SELECT` that lists non-secret columns of a table answers as before; `SELECT *` or `json_agg(u)` on `users` must now list the columns (with `RAW_SQL_ENFORCE=false` it is logged and run the old way).

### Added
- `rails thecore:db:raw_grants`: idempotent, rebuilds the role and its grants (new non-secret columns become readable, new tables are readable at once), runs by itself at the end of `rails thecore:db:seed` and, the first time, from the migration `ApplyThecoreRawGrants`. It needs a superuser database user; otherwise it warns and the deploy goes on.
- `GET /api/v2|v3/info/raw_sql` (authenticated): `{ "protection": "full" | "reduced", "reasons": [...], "enforce": true | false }`. A reduced protection is also logged at every `rails server` boot.

## [3.15.0] - 2026-11-25

### Security
- **`raw/sql` runs one plain SELECT, read-only, with limits** (host ADR 0048, private ticket 5835). Every authenticated user can still call it. PostgreSQL's own parser (`pg_query` >= 6.2.5, a new dependency) accepts exactly one `SELECT` without `INTO`, `FOR UPDATE/SHARE`, data-modifying statements or side-effect functions. The query runs through `select_all` in a `READ ONLY` transaction of its own with a statement timeout, lock timeout, `work_mem` and `temp_file_limit`, is always rolled back, and leaves no session advisory lock behind. Limits: `RAW_SQL_*` ENV (README). A correct `SELECT` answers exactly as before.
- Errors are `{ "error", "reason"[, "sqlstate"] }` and never carry PostgreSQL's message: v2 400 as before, v3 422 (413 for a result over the cap) instead of 400.
- `RAW_SQL_ENFORCE=false` (per installation, while a frontend is verified): a rejected query is logged as an `IntegrationLog` warning, when the host has that model, and run the old way.
- **The OAuth token exchange `POST /api/v2/auth/jwt` and `/api/v3/auth/jwt` is removed** (private ticket 5860), with `Api::V3::Auth::OauthController`. No frontend used it. The OmniAuth callback is unchanged.

### Fixed
- A path that names no class (`POST /api/v2/no_such_things`, or a custom action on it) answers 404 instead of 500.

## [3.14.1] - 2026-11-25

### Removed
- The example `.gitlab-ci.yml` (Ruby 3.1.2), never run since the repository lives on GitHub; CI is `.github/workflows/gempush.yml` (private ticket 6261).

## [3.13.3] - 2026-11-24

### Fixed
- **A non-hash `a`/`json_attrs` answers 400, not 500** (private ticket 6258). `?a=1` or `?json_attrs=1` raised `NoMethodError` in `json_attrs`, after create, update and custom actions had already saved. A `before_action` on every action that serializes through `json_attrs` (index, show, create, update/patch and all custom actions) now answers 400 `{"error": "The a parameter must be a hash, e.g. a[only][]=id"}` in every environment, before any side effect. Hash forms, an empty value and unknown parameters behave as before; a plain destroy and v3 standard actions, which never read `a`, are unaffected.

## [3.13.2] - 2026-11-24

### Fixed
- **JSON rendering with `include:` works on Rails 8.1** (private ticket 6089). `AutoIncludeJson` wrote the sanitized includes back into the options hash it received, and Rails 8.1's JSON encoder passes `as_json` a frozen one: every `to_json`/`as_json` with `include:` raised `FrozenError` (v2 create/index, v3 authenticate, any host `record.to_json(json_attrs)`). It now passes a sanitized copy on and leaves the caller's options, often a model's shared `json_attrs`, untouched. Same output on Rails 7.2.

### Changed
- The test suite and its CI run on Rails 8.1 (`~> 8.1, >= 8.1.4.1`, minitest 5); `RAILS_VERSION=7.2` runs the same suite on 7.2.4 locally (best effort, not in CI). The gemspec names no Rails version: dual support (host ADR 0033) means its dependencies keep resolving on 7.2 too.

## [3.13.1] - 2026-10-29

### Security
- **The generic API never instantiates the class named by the path** (private ticket 5884). `Api::ModelResolver` turned the first path segment into a class and called `.new` on it to check it was a model, so with any valid JWT `GET /api/v2/tempfiles` ran `Tempfile.new` and created a file on the server. It now only inspects the class (`safe_constantize`, then a concrete `ActiveRecord::Base` subclass); anything else still answers 404.
- `config/brakeman.ignore` documents Brakeman's High `UnsafeReflection` on `"Endpoints::#{params[:ctrl]}".constantize` in `public_custom_action?` as a false positive: ActiveSupport's `constantize` never falls back to a top-level constant, so only an existing `Endpoints::*` class can be loaded.

## [3.13.0] - 2026-10-28

### Security
- **`SECRET_KEY_BASE` can be rotated without logging app users out** (private ticket 5836) — `JsonWebToken.decode` also accepts a token signed with `SECRET_KEY_BASE_PREVIOUS`, but only until `SECRET_KEY_BASE_PREVIOUS_EXPIRES_AT` (ISO 8601; without it, or once it has passed, the previous key is ignored). Every authenticated response already renews the token with the current key, so active sessions move to the new key on their next request. Only a bad signature falls back to the previous key: an expired token stays expired. Cookies are deliberately not rotated (only admins use them, and a public old key must not keep validating forged sessions).

## [3.12.2] - 2026-10-28

### Security
- **OAuth callback takes the identity only from OmniAuth** (private ticket 5837) — `Api::V2::Auth::OauthController#callback` (and v3) read `email` from the request parameters, so a single unauthenticated `POST /api/v2/auth/<provider>/callback` with `email=` returned a JWT for that user (when OAuth env vars are set). It now reads only `request.env['omniauth.auth']`, set by the OmniAuth middleware after verifying the login with the provider, and answers 401 without it. The top-level `/auth/:provider/callback` now routes straight to the controller instead of redirecting, which used to drop that verified hash.

## [3.12.1] - 2026-10-28

### Changed
- The `POST /api/v2/authenticate` example (README, OpenAPI v2 description) no longer shows `Change#1`, the old fixed admin seed password that thecore_auth_commons 3.6.2 removed; it shows `<password>`.

## [3.9.1] - 2026-09-08

### Fixed
- **`lib/non_crud_endpoints.rb` require order** — `cattr_accessor :definitions` ran before anything guaranteed ActiveSupport's `Class` core-ext was loaded, raising `NoMethodError: undefined method 'cattr_accessor'` under the plain minitest boot path (masked under rspec, which boots the full dummy Rails app first). Now requires `active_support/core_ext/class/attribute_accessors` directly.
- Pinned `json < 3.0` in the dev `Gemfile` — json 3.0+ turns ActiveSupport's `quirks_mode:` `JSON.generate` option into a hard `ArgumentError` under Rails 7.2 (test/dev tooling only, does not affect the published gem).

## [3.9.0] - 2026-09-02

### Added
- **`ModelDrivenApiDefaultJsonAttrs`** (`lib/concerns/model_driven_api_default_json_attrs.rb`) — gives every `ApplicationRecord` subclass a default `json_attrs = { except: [] }` (all columns, no `methods`, no `include`) with no explicit `Api::ModelName` concern required, registered into `ThecoreBackendCommons::DefaultModuleRegistry` (requires `thecore_backend_commons ~> 3.5`). A model with its own `Api::ModelName` concern is unaffected — the explicit `include` always runs after and overrides the default. See `docs/agents/serialization.md` for the `instance_methods(false)`/`/info/schema`+`/info/dsl` rationale.

## [3.8.0] - 2026-06-30

### Added
- **`POST broadcast_push`** — new custom action on `Endpoints::PushSubscriber`; sends the same push notification to all active subscribers (`expired_at IS NULL`) in a single `insert_all` + one `PushDispatchJob` per subscriber (async). Accepts `title` (required), `body` (required), `message_type` (optional, default `"communication"`), `url`, `icon`, `current_user_id`. Response: `{ enqueued: N }`.
- **`send_push` bulk mode** — `push_subscriber_ids` array parameter; creates messages via `insert_all` with `returning:` for performance and enqueues one `PushDispatchJob` per valid subscriber. Invalid/inactive IDs are returned in a `failed` array. Response: `{ created: [...], failed: [...] }`.

### Fixed
- **`send_push` and `acknowledge` serialization error** — `check_for_custom_action` was serializing the response body using `PushSubscriber.json_attrs` (which includes `user`), but both actions return a `PushMessage` instance (which has `sender`, not `user`), causing `NoMethodError: undefined method 'user' for an instance of PushMessage`. Fixed by pre-serializing responses with `message.as_json(PushMessage.json_attrs)`.

## [3.7.0] - 2026-06-16

### Changed
- **`jwt` dependency bumped from `~> 2.4` to `~> 3.0`** — aligns with `web-push ~> 3.0` (the actively maintained pushpad fork of the abandoned webpush gem). jwt 3.x is backward compatible with existing `JWT.encode`/`JWT.decode` usage (no API changes needed).

## [3.6.4] - 2026-06-16

### Added

- **Public (unauthenticated) custom actions** — `NonCrudEndpoints.public_action(:action_name)` registers an action as requiring no authentication. `authenticate_request` and `authorize!` are skipped for these actions in both v2 and v3 controllers. The `Endpoints::<Model>` class is force-loaded in `public_custom_action?` so the registry is populated before the before-action chain runs.

- **Push subscription endpoints** (`app/models/endpoints/push_subscriber.rb`)
  - `GET /api/v2/push_subscribers/custom_action/vapid_public_key` — returns `{ vapid_public_key: }` from `ThecoreSettings` (ns: `:vapid`, key: `:public_key`); **no authentication required**
  - `GET /api/v3/push_subscribers/custom_action/vapid_public_key` — same, v3 prefix; no authentication required
  - `POST /api/v2/push_subscribers/custom_action/subscribe` — registers or updates a `PushSubscriber` for the authenticated user; returns 201 on create, 200 on update; re-subscribing an expired subscriber resets `expired_at` to nil; requires authentication
  - `POST /api/v2/push_subscribers/custom_action/send_push` — creates a `PushMessage` for the given `push_subscriber_id` (active subscribers only) and dispatches it via `ThecoreBackendCommons::PushNotificationService.dispatch`; returns 201 on success, 404 if subscriber not found, 422 on validation failure; requires authentication
  - `POST /api/v2/push_subscribers/custom_action/acknowledge` — marks a `PushMessage` as received (`received_at`) or read (`read_at`) based on `received: true` / `read: true` params; idempotent (only sets if nil); returns 200 on success, 404 if message not found; requires authentication

### Fixed

- **`api_error` not halting the before-action chain** — `head status && return if errors.blank?` was parsed as `head(status && return)`, causing `return` to exit `api_error` before `head` was called and leaving no response rendered. Replaced with an explicit `if/head/return` block in `lib/concerns/api_exception_management.rb`.

## [3.6.3] - 2026-06-08

### Added

- **API v3 — full feature parity with v2 surface**
  - `POST /api/v3/authenticate` — same plain JSON + `Token` header as v2 (`Api::V3::AuthenticationController`)
  - `GET /api/v3/info/*` — all info endpoints (version, heartbeat, ntp, roles, schema, dsl, translations, settings) now available under the v3 prefix via `Api::V3::InfoController` (inherits v2 unchanged)
  - `GET /api/v3/info/swagger` / `openapi` — v3-accurate OpenAPI 3.0 spec: JSON:API envelopes, `filter[field]`/`sort`/`page[number|size]` params, PATCH-only, 204 on delete, no search endpoint
  - Custom actions (`?do=` and `/custom_action/:action`) now routed and dispatched in v3; responses are plain JSON (not JSON:API envelopes)

- **JSON:API sideloading (hybrid)**
  - Default sideloads from `json_attrs[:include]`; client overrides with `?include=assoc1,assoc2`; `?include=` (empty) suppresses all sideloads
  - Nested serializers generated as `<AssocModel>For<ParentModel>Serializer`; always flat (one level) to prevent circular-association loops

- **JSON:API sparse fieldsets** — `?fields[type]=f1,f2` narrows attributes returned per resource type

- **`json_attrs[:methods]`** — virtual attributes in v3 serializers via `object.send(method_name)`; `send` (not `public_send`) supports private methods injected by `thecore_backend_commons`

- **`json_attrs[:include]`** — association entries declare relationships on the generated serializer and become default sideloads

### Changed

- **`Api::V3::SerializerFactory`** now delegates attribute resolution to `Api::ResourceAttributeSet.for(model_class)` — single source of truth for `only:`/`except:`/`methods:`/`include:` resolution shared with the OpenAPI generator
- **`extract_model`** now delegates to `Api::ModelResolver.resolve` — raises typed `Api::ModelResolver::NotFound` for non-AR classes; returns `nil` (no 404) for model-less controllers (info endpoints)
- **`check_for_custom_action`** now delegates to `Api::CustomActionDispatcher.call` — IoT workaround removed (see below)
- **OpenAPI generation extracted** from info controllers into `Api::OpenApi::Base` / `V2` / `V3`; info controllers now own only the outer spec envelope and call `.new(models, request).generate`

### Removed

- **IoT bearer-token-in-action-name workaround** — `params[:do].split("-")` used to extract a bearer token embedded in the `?do=` action name for devices unable to send `Authorization` headers. This is removed. Bearer tokens must be sent via `Authorization: Bearer <token>`. `params[:do]` is now always the literal action name.

### Internal

- `lib/api/resource_attribute_set.rb` — new `Struct`-based value object for `json_attrs` resolution
- `lib/api/model_resolver.rb` — new class encapsulating model-from-params resolution with typed error
- `lib/api/custom_action_dispatcher.rb` — new class encapsulating custom action detection and dispatch
- `lib/api/open_api/base.rb` — shared OpenAPI type helpers (`compute_type`, `create_properties_from_model`)
- `lib/api/open_api/v2.rb` — v2 OpenAPI path generator (extracted from `Api::V2::InfoController`)
- `lib/api/open_api/v3.rb` — v3 OpenAPI path generator (extracted from `Api::V3::InfoController`)
- `app/controllers/api/v2/info_controller.rb` reduced from 1435 to 129 lines
- `app/controllers/api/v3/info_controller.rb` reduced from 377 to 37 lines

## [3.0.0] - 2022-07-08

- Initial release aimed at Rails 7 and Ruby 3
