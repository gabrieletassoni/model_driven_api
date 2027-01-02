# CLAUDE.md — model_driven_api

This is a Rails engine gem (`model_driven_api`) that auto-generates a versioned REST API at `/api/v2/` (plain JSON, Ransack-powered) and `/api/v3/` (JSON:API-compliant) by introspecting ActiveRecord models at runtime. It is developed in a Thecore Workspace, as `atoms/model_driven_api`, next to the apps that use it.

Every request goes through `Api::V2::ApplicationController` (v3 inherits it): JWT auth, model resolution, CanCan authorization, CRUD. Public gem on GitHub, on the **ATOM CI line** (thecore ADRs 0011–0016): `.github/workflows/gempush.yml` is only a thin caller of `gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3`, which lints (rubocop on the shared base), runs the minitest suite in `test/dummy` on PostgreSQL with the SimpleCov floor in `.coverage-floor.yml`, runs brakeman and bundler-audit, builds the SBOM and the licence gate (blocking) on every push, PR and nightly; a push to `release/3` with a new version in `lib/model_driven_api/version.rb` publishes it to RubyGems only when every job is green, with the SBOM on the GitHub release. Behaviour inventory and the Optional integrations classification (ADR 0014): `docs/BEHAVIOUR_INVENTORY.md`.

## Where things are

```
app/controllers/api/v2/  application (core CRUD + auth), authentication, auth/{oauth,subject_oauth}, info, raw (SQL)
app/controllers/api/v3/  JSON:API layer on v2: application, authentication, info, raw, users
app/models/endpoints/    push_subscriber.rb (custom endpoints)
lib/model_driven_api.rb  gem entrypoint (explicit requires: pagy, jsonapi/serializer)
lib/model_driven_api/    engine.rb, version.rb, current.rb (per-request state)
lib/api/                 model_resolver, custom_action_dispatcher, browser_session, subject_session, subject_oauth, subject_login_code, resource_attribute_set, hidden_secrets, v2/request_json_attrs,
                         open_api/{base,v2,v3}, v3/serializer_factory
lib/                     json_web_token.rb, safe_sql_executor.rb, non_crud_endpoints.rb, concerns/
config/initializers/     default_json_attrs_registration.rb, request_json_attrs.rb
test/  test/dummy/       minitest + PostgreSQL Dummy app (test/support: records, env, auth helpers)
docs/adr/  docs/agents/  GLOSSARY.md  AGENTS.md (orientation map)
```

## Read before working on…

| Topic | File |
| --- | --- |
| Entry point, v2/v3 controllers and request flow, Ransack search, routes | `docs/agents/request-pipeline.md` |
| `json_attrs`, `SerializerFactory`, host-model concerns, default `json_attrs` | `docs/agents/serialization.md` |
| Custom actions (`?do=`, `NonCrudEndpoints`, `public_action`, subject actions and subject sessions), PushSubscriber endpoints | `docs/agents/custom-actions.md` |
| JWT and key rotation, raw SQL, `info/version`, `info/settings`, OpenAPI generation | `docs/agents/jwt-raw-sql-info-openapi.md` |
| Key invariants and gotchas (full text of the rules below) | `docs/agents/invariants-and-gotchas.md` |
| Dummy app, schema, test helpers | `docs/agents/testing.md` |
| CodeQL, secret scanning, Dependabot, `brakeman.ignore` | `docs/agents/security-scanning.md` |
| Issues (GitHub), triage labels, glossary/ADR layout | `docs/agents/issue-tracker.md`, `triage-labels.md`, `domain.md` |

## Commands

```bash
# Tests, as CI does (from the gem root; PG* variables or DATABASE_URL for the server,
# MODEL_DRIVEN_API_TEST_DB for a database of your own)
(cd test/dummy && RAILS_ENV=test bin/rails db:create)   # first run
bundle exec rake test
bundle exec rake test TEST=test/lib/json_web_token_test.rb

# Lint: rubocop at the version pinned by the line (ci/versions.yml, 1.93.0 + rubocop-rails 2.38.0)
rubocop _1.93.0_

# Release a new version:
# 1. Bump lib/model_driven_api/version.rb (and CHANGELOG.md)
# 2. Commit and push to release/3: the line publishes it only if every job is green
```

Lint: `.rubocop.yml` inherits the line's shared base; `.rubocop_todo.yml` freezes the offences that existed at the adoption (2026-12-07, refreshed 2026-12-10 for the 3.22–3.23 subject-session code). Lint blocks from then on: new code is clean, and a file you touch gets its frozen offences fixed when practical (never mass-autocorrect, never add todo entries for new code).

Tests run on PostgreSQL only, never SQLite, minitest only (no RSpec since 3.24.0). `Gemfile.lock` is untracked: run `bundle update` before pushing so the local resolution matches CI's.

## Rules most tasks need

- **UTC-only backend, enforced at boot** (`ModelDrivenApi.enforce_utc!`). Never reintroduce a global `as_json` override on time classes.
- Serialization options from the request (`a` / `json_attrs`) go through `Api::V2::RequestJsonAttrs.from_params`, and every record applies its own class's rules (ADR 0006): associations only, hidden secrets never, undeclared `methods` only if public, not a callback, ours (host or thecore gem), no `!`/`=`, no required args, run under `while_preventing_writes`. Never pass request options to `as_json` unmarked.
- `params` is `request.parameters`: never use `params.require(...).permit(...)`.
- `update` and `patch` are the same method.
- CRUD authorization is **per record**: never `authorize! :action, @model` alone where records are read or written (CanCanCan ignores conditions on a class). `show`/`update`/`destroy` authorize `@record`, the multi actions `authorize_each!`, `index` reads `authorized_scope(:index)` (`docs/agents/request-pipeline.md`).
- Every runtime dependency needed at class-body evaluation (`pagy`, `jsonapi/serializer`) is `require`d explicitly in `lib/model_driven_api.rb`; add any new runtime dependency's constant to `test/lib/self_contained_require_test.rb`, and the gem to the gemspec (the Dummy app declares only this gem).
- A model's **API-hidden secrets** (`Api::HiddenSecrets.for(model)`: since 3.25.0 every column named like a secret, `passw secret token _key crypt salt certificate otp ssn cvv cvc`, unless the model lists it in `api_readable_secrets`; plus what it hides through its default `serializable_hash`, its `json_attrs[:except]` or `write_only_attributes`, e.g. Devise's `encrypted_password`, `LdapServer#admin_password`, `UsedToken#token`, `PushSubscriber#auth`) are never readable: `ResourceAttributeSet` drops them for v3, the v2 CRUD answers add them to `except`, `RequestJsonAttrs` drops them from v2 request options, `ransackable_attributes` for Ransack (v2 `q`, v3 `filter`/`sort`). v3 `sort` only takes `ransortable_attributes`. Private ticket 6313.
- `Api::ResourceAttributeSet.for(model)` is the single source of truth for `json_attrs[:only/:except/:methods/:include]`: never inline it. Compose `json_attrs` with `ModelDrivenApi.smart_merge`, never plain `merge`.
- `SerializerFactory` uses `send`, not `public_send`, for `methods:`, and caches serializers per class until restart.
- OpenAPI paths live in `Api::OpenApi::V2/V3`, not in the info controllers.
- `extract_model` never instantiates the class named by the request path.
- A user's JWT is read only from `Authorization: Bearer <jwt>` (3.25.0) or, in cookie mode and without that header, from the session cookie; machine tokens only through the `Authorize<Header>` commands.
- Cookie mode (`THECORE_SESSION_MODE=cookie`, `Api::BrowserSession`, ADR 0009): no answer to a request with an `Origin`, or authenticated by the cookie, carries a User's `Token` (the OAuth callback still does, #59); only a login and the cookie itself set the cookie, never `Authorization` or a machine token; a cookie-authenticated write or custom action passes `Api::BrowserSession.forgery` before anything runs or is renewed. Legacy mode, the default, never changes.
- A custom action is named only by its route (`Api::CustomActionDispatcher.routed_name`, which wins) or `?do=`; only the route skips the JWT or the CRUD permission check. Never decide a check or the model from `params[:action_name]`, `params[:ctrl]` or `params[:path]`: a client can send them on any path (MDA-166); read `request.path_parameters`.
- Public custom actions (`public_action`) skip JWT and CanCan; `params[:current_user_id]` is nil there (a client's value is dropped). Other custom actions get CanCan's `authorize! :<action>` only when `security.authorize_custom_actions` is on (default off, 3.25.0); an action is a method the endpoint class or its modules define, never an inherited `Object`/`NonCrudEndpoints` one.
- Subject sessions (ADR 0007, `docs/agents/custom-actions.md`): a non-User subject's token (`Api::SubjectSession`) is signed with its own derived key and must never authenticate as a User, nor a User's JWT as a subject; subject actions take the subject id only from the token (client value dropped); endpoints may set only the `Token` response header.
- Subjects' OAuth sign-in (ADR 0008): identity only from `omniauth.auth`, no `users` row, never a token in a URL, the return URL only from `SUBJECT_OAUTH_RETURN_URL`, Entra ID never on a shared tenant; `Api::SubjectLoginCode` never an `ApplicationRecord` nor in `app/models` (a row opens a session).
- Custom-action and v3 raw SQL responses are plain JSON, never JSON:API envelopes.
- User SQL (`raw/sql`) goes only through `SafeSqlExecutor`: never `connection.execute` it, never return PostgreSQL's message (host ADR 0048); it runs as the `thecore_raw` role, whose grants `rails thecore:db:raw_grants` rebuilds after every `thecore:db:seed`. Reduced protection fails closed (`protection_reduced`) unless `RAW_SQL_ALLOW_REDUCED=true`; the opt-in `RAW_SQL_ENFORCE=false` fallback reruns only parser/size rejections, as `thecore_raw` when protected, never `not_permitted` (3.25.0, #22).
- `info/settings` never returns a Secret setting's value (`null`, `ThecoreSettings::Setting.secret_key?`): never add an endpoint that returns `raw` of a secret.
- v2 index on an empty collection answers 404 with `[]` (unless `always_ok=true`): a contract, don't change it.
- `ApiExceptionManagement` handlers answer in every environment but development (3.25.0); the `StandardError` catch-all is declared **first**; a 500 is always `{"error":"Internal server error","request_id":...}` (the message only logged). Never map `NoMethodError`.
- `append_migrations` compares roots with `==`, never `.match`.
- **Never add host-app models or tables to the dummy app**; regenerate its schema from the dependency chain.
- CORS (MDA-134) has a single owner, this gem: `config/initializers/cors_api_thecore.rb` covers `ModelDrivenApi.cors_paths` (`/api/*`, `/cable`, `/rails/active_storage/*` and the Active Storage routes under the host's `config.active_storage.routes_prefix`, `/` on SPOT hosts via thecore_backend_commons), read when the middleware stack is built. A path a frontend `fetch()`es cross-origin goes there, never into an nginx in front of the backend.
- Secret scanning push protection: if it fires on a real secret, remove it and rotate; never bypass it.
- Keep this file or the `docs/agents/` file it points to accurate whenever the behaviour it describes changes.

## Agent skills

### Issue tracker

Tasks, issues, bugs, tickets and specs for this repository live **only** in its GitHub Issues
(`gabrieletassoni/model_driven_api`), handled with the `gh` CLI. See `docs/agents/issue-tracker.md`.

**Mandatory rule.** Whenever a skill or development work creates, reads, updates, comments on,
assigns, blocks or closes a task, issue, bug, ticket or spec (for example /to-tickets, /to-spec,
/triage, /wayfinder, /implement, /diagnosing-bugs, /code-review, closing a piece of work, a bug found
during a session), do it in this repository's GitHub Issues following `docs/agents/issue-tracker.md`.
Never use private tracker, `.scratch/` or local Markdown files as a tracker: private tracker is only for the repositories
on Bancolini's GitLab. `#123` means a GitHub issue number of this repository. If `gh` doesn't work,
stop and say so instead of falling back to another tracker.

### Triage labels

The five canonical triage roles map to GitHub labels with the same name (`needs-triage`,
`needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root, created lazily when the first
term or decision is resolved. See `docs/agents/domain.md`.

### Skills

Matt Pocock's skills come from the `mattpocock-skills` Claude Code plugin installed on the
developer's **host** (`claude plugins install mattpocock-skills`, official marketplace), never
vendored here: no `.agents/skills/`, `.claude/commands/` or `skills-lock.json`. Its `ask-matt` skill
maps how the skills connect.
