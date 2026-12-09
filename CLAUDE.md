# CLAUDE.md — model_driven_api

This is a Rails engine gem (`model_driven_api`) that auto-generates a versioned REST API at `/api/v2/` (plain JSON, Ransack-powered) and `/api/v3/` (JSON:API-compliant) by introspecting ActiveRecord models at runtime. It lives as a git submodule inside a parent Thecore application.

Every request goes through `Api::V2::ApplicationController` (v3 inherits it): JWT auth, model resolution, CanCan authorization, CRUD. Public gem on GitHub; `.github/workflows/gempush.yml` runs the test suite (PostgreSQL 15, Ruby 3.3, JUnit report kept as the `junit` artifact) on every push and pull request on `release/3`; on a push its `publish` job runs only when the tests are green, and only for a version in `lib/*/version.rb` with no tag yet: it pushes the gem to RubyGems, then tags it and creates the GitHub release with the JUnit report attached. If a rerun finds the version already on RubyGems (the tag push failed after the gem push), it skips the push and creates the tag and the release. A red test never publishes.

## Where things are

```
app/controllers/api/v2/  application (core CRUD + auth), authentication, auth/oauth, info, raw (SQL)
app/controllers/api/v3/  JSON:API layer on v2: application, authentication, info, raw, users
app/models/endpoints/    push_subscriber.rb (custom endpoints)
lib/model_driven_api.rb  gem entrypoint (explicit requires: pagy, jsonapi/serializer)
lib/model_driven_api/    engine.rb, version.rb, current.rb (per-request state)
lib/api/                 model_resolver, custom_action_dispatcher, subject_session, resource_attribute_set, hidden_secrets, v2/request_json_attrs,
                         open_api/{base,v2,v3}, v3/serializer_factory
lib/                     json_web_token.rb, safe_sql_executor.rb, non_crud_endpoints.rb, concerns/
config/initializers/     after_initialize_for_model_driven_api.rb, default_json_attrs_registration.rb, request_json_attrs.rb
spec/  test/dummy/       RSpec + PostgreSQL dummy app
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
| Dummy app, schema, spec helpers | `docs/agents/testing.md` |
| CodeQL, secret scanning, Dependabot, `brakeman.ignore` | `docs/agents/security-scanning.md` |
| Issues (GitHub), triage labels, glossary/ADR layout | `docs/agents/issue-tracker.md`, `triage-labels.md`, `domain.md` |

## Commands

```bash
# Run specs (from inside the submodule directory)
bundle exec rspec
# As CI does, with the JUnit XML
bundle exec rspec --format progress --format RspecJunitFormatter --out tmp/junit/rspec.xml

# Lint (CI runs it before the specs, and a red lint never publishes)
bundle exec standardrb

# Release a new version:
# 1. Bump lib/model_driven_api/version.rb
# 2. Commit and push to release/3 — CI publishes it only if the specs are green
```

Lint: `standard` (Gemfile, `.standard.yml`). Files that had offenses when it was added (2026-11-26) are listed in `.standard_todo.yml` and not linted: when you touch one, fix it (`bundle exec standardrb --fix <file>`, check the diff) and remove its entry; never add an entry. `Style/EvalWithLocation` is disabled inline where a spec fakes a method's file on purpose.

Tests run on PostgreSQL only, never SQLite. First run: `RAILS_ENV=test bin/rails db:create` from the gem root (`test/dummy` has no `bin/`).

## Rules most tasks need

- **UTC-only backend, enforced at boot** (`ModelDrivenApi.enforce_utc!`). Never reintroduce a global `as_json` override on time classes.
- Serialization options from the request (`a` / `json_attrs`) go through `Api::V2::RequestJsonAttrs.from_params`, and every record applies its own class's rules (ADR 0006): associations only, hidden secrets never, undeclared `methods` only if public, not a callback, ours (host or thecore gem), no `!`/`=`, no required args, run under `while_preventing_writes`. Never pass request options to `as_json` unmarked.
- `params` is `request.parameters`: never use `params.require(...).permit(...)`.
- `update` and `patch` are the same method.
- CRUD authorization is **per record**: never `authorize! :action, @model` alone where records are read or written (CanCanCan ignores conditions on a class). `show`/`update`/`destroy` authorize `@record`, the multi actions `authorize_each!`, `index` reads `authorized_scope(:index)` (`docs/agents/request-pipeline.md`).
- Every runtime dependency needed at class-body evaluation (`pagy`, `jsonapi/serializer`) is `require`d explicitly in `lib/model_driven_api.rb`; add any new runtime dependency's constant to `spec/lib/self_contained_require_spec.rb`.
- A model's **API-hidden secrets** (`Api::HiddenSecrets.for(model)`: secret-named columns the model already hides through its default `serializable_hash`, its `json_attrs[:except]` or `write_only_attributes`, e.g. Devise's `encrypted_password`, `LdapServer#admin_password`) are never readable: `ResourceAttributeSet` drops them for v3, `RequestJsonAttrs` for v2 request options, `ransackable_attributes` for Ransack (v2 `q`, v3 `filter`/`sort`). v3 `sort` only takes `ransortable_attributes`. Private ticket 6313.
- `Api::ResourceAttributeSet.for(model)` is the single source of truth for `json_attrs[:only/:except/:methods/:include]`: never inline it. Compose `json_attrs` with `ModelDrivenApi.smart_merge`, never plain `merge`.
- `SerializerFactory` uses `send`, not `public_send`, for `methods:`, and caches serializers per class until restart.
- OpenAPI paths live in `Api::OpenApi::V2/V3`, not in the info controllers.
- `extract_model` never instantiates the class named by the request path.
- Public custom actions (`public_action`) skip JWT and CanCan; `params[:current_user_id]` is nil there.
- Subject sessions (ADR 0007, `docs/agents/custom-actions.md`): a non-User subject's token (`Api::SubjectSession`) is signed with its own derived key and must never authenticate as a User, nor a User's JWT as a subject; subject actions take the subject id only from the token (client value dropped); endpoints may set only the `Token` response header.
- Custom-action and v3 raw SQL responses are plain JSON, never JSON:API envelopes.
- User SQL (`raw/sql`) goes only through `SafeSqlExecutor`: never `connection.execute` it, never return PostgreSQL's message (host ADR 0048); it runs as the `thecore_raw` role, whose grants `rails thecore:db:raw_grants` rebuilds after every `thecore:db:seed`. Sole exception: the opt-in `RAW_SQL_ENFORCE=false` fallback, which reruns a rejected query the old way.
- `info/settings` never returns a Secret setting's value (`null`, `ThecoreSettings::Setting.secret_key?`): never add an endpoint that returns `raw` of a secret.
- v2 index on an empty collection answers 404 with `[]` (unless `always_ok=true`): a contract, don't change it.
- `ApiExceptionManagement` handlers are production-only; the `StandardError` catch-all is declared **first**. Never map `NoMethodError`.
- `append_migrations` compares roots with `==`, never `.match`.
- **Never add host-app models or tables to the dummy app**; regenerate its schema from the dependency chain.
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
