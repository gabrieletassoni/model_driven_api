# model_driven_api

Part of the [Thecore framework](https://github.com/gabrieletassoni/thecore/tree/release/3).

A Rails engine that auto-generates a versioned REST API by introspecting your ActiveRecord models at runtime. No per-model controllers or serializers needed — the schema drives everything.

| Version | Base path | Format | Query style |
|---|---|---|---|
| v2 | `/api/v2/` | Plain JSON | Ransack predicates (`q[field_eq]=value`) |
| v3 | `/api/v3/` | JSON:API | `filter[field]=value`, `sort=field`, `page[number]=N` |

---

## Features

- Full CRUD for every `ApplicationRecord` subclass with zero boilerplate
- **v2**: Ransack-powered filtering and sorting (GET and POST search endpoint)
- **v3**: JSON:API-compliant envelopes; filter/sort/page query params; Pagy pagination
- JWT authentication with sliding token expiration (shared by v2 and v3)
- OAuth2 support: Google Workspace and Microsoft Entra ID
- LDAP / Active Directory authentication (via host app headers)
- Custom actions on any model — two patterns supported (v2 and v3)
- Raw SQL endpoint (v2 and v3): one plain SELECT, read-only, with limits
- Self-generated OpenAPI 3.0 / Swagger documentation (v2 and v3)
- JSON:API sideloading with hybrid defaults (`json_attrs[:include]` + `?include=` override)
- JSON:API sparse fieldsets (`?fields[type]=f1,f2`)
- `Content-Range` header for react-admin and similar frontends (v2)

---

## Installation

Add to your host app's `Gemfile`:

```ruby
gem 'model_driven_api', '~> 3.6'
```

The gem declares `pagy ~> 9.0` as a runtime dependency and explicitly requires it at load time. No additional configuration is needed for pagination to work.

Include the engine concerns in your host models:

```ruby
# app/models/application_record.rb
class ApplicationRecord < ActiveRecord::Base
  include ModelDrivenApiApplicationRecord
end

# app/models/user.rb
class User < ApplicationRecord
  include ModelDrivenApiUser
end

# app/models/role.rb
class Role < ApplicationRecord
  include ModelDrivenApiRole
end
```

Run migrations:

```bash
bundle exec rails db:migrate
```

---

## Authentication

### JWT (email/password)

```http
POST /api/v2/authenticate
Content-Type: application/json

{ "auth": { "email": "admin@example.com", "password": "<password>" } }
```

Response body: User JSON. Response header: `Token: <jwt>`.

Every subsequent authenticated request returns a fresh `Token` header (sliding expiration). Clients must read this header and store the new token on every response.

Token expiry is controlled by the `SESSION_TIMEOUT_IN_MINUTES` env var (default: 31 minutes; an invalid value falls back to 31). Every token carries `exp`.

A locked user (`users.locked`) gets the same answer as a wrong password, and a token issued before the lock answers `401` and is not renewed.

When `ALLOW_MULTISESSIONS=false`, each login invalidates all previous tokens for the user (stored in the `used_tokens` table), and each renewal invalidates the token just used: always send the latest `Token`.

### Session mode: browsers without the token

`THECORE_SESSION_MODE` says how browsers hold the session, one mode per installation ([ADR 0009](docs/adr/0009-browser-sessions-in-an-httponly-cookie.md)):

- **`legacy`** (default, also when unset or blank): everything above, the frontend stores the token itself.
- **`cookie`**: the backend keeps the JWT in the cookie `__Host-thecore_session` (`HttpOnly`, `Secure`, `SameSite=Strict`, host-only, gone when the browser closes), renewed on every authenticated answer. No answer to a User's browser carries a `Token` header, except the OAuth callback ([#59](https://github.com/gabrieletassoni/model_driven_api/issues/59)); [subject sessions](docs/adr/0007-sessions-for-non-user-subjects.md) still use theirs ([#60](https://github.com/gabrieletassoni/model_driven_api/issues/60)).

Any other value stops the boot, and so does `cookie` with `CORS_ORIGINS` missing, blank or containing `*`: list the exact origins of the frontends. Frontends and backend must be on the same site (e.g. sibling subdomains), over HTTPS. Cookies ignore the port: two backends in cookie mode need two host names.

A frontend in cookie mode:

```js
// Sign in: the answer is the user's JSON and sets the cookie.
await fetch(`${API}/api/v2/authenticate`, {
  method: "POST",
  credentials: "include",
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify({ auth: { email, password } }),
});

// Every write (any method but GET and HEAD), and every custom action with any method, needs X-Thecore-CSRF.
await fetch(`${API}/api/v2/items/1`, {
  method: "PATCH",
  credentials: "include",
  headers: { "Content-Type": "application/json", "X-Thecore-CSRF": "1" },
  body: JSON.stringify({ item: { name: "New name" } }),
});
```

- A write with the cookie from an origin not in `CORS_ORIGINS` (a sibling subdomain and the backend's own pages included), or without the header, answers `403`: nothing runs and the session is not renewed. A login from such an origin answers `403` too.
- Do not send `Authorization`: when both are sent it wins over the cookie, and the answer renews neither.
- With `ALLOW_MULTISESSIONS=false` each answer retires the cookie just used, so send requests one at a time, as with the header.

Clients that are not browsers send no `Origin` and use `Authorization: Bearer` and the `Token` header in either mode.

### Bearer token usage (v2 and v3)

Apart from the cookie of cookie mode, a user's JWT is accepted **only** as `Authorization: Bearer <jwt>` (3.25.0): a bare token or another scheme answers `401`.

```http
GET /api/v2/items
Authorization: Bearer <jwt>

GET /api/v3/items
Authorization: Bearer <jwt>
Accept: application/vnd.api+json
```

---

## OAuth2 Authorization

OAuth2 is enabled when the relevant environment variables are set (see below). The only flow is the server-side OmniAuth callback (the frontend token exchange `POST /api/v2|v3/auth/jwt` was removed in 3.15.0).

### Server-side OmniAuth callback

Register `https://yourdomain/auth/:provider/callback` as the redirect URI (`:provider` is `microsoft` or `google`). That path goes straight to `Api::V2::Auth::OauthController#callback`, not through a redirect, which would drop the verified `request.env['omniauth.auth']`; it returns the user JSON and a `Token` header. The identity comes only from OmniAuth, never from request parameters.

The browser ends on the backend's page: a frontend on another origin does not see the token.

### Sign-in of non-User subjects

With `SUBJECT_OAUTH_RETURN_URL` set, the same providers also sign in the host's API subjects (e.g. employees who are not Users), when the host configures `Api::SubjectSession.oauth_resolver`. Register `https://yourdomain/auth/subject/:provider/callback` as a further redirect URI. The app starts with a page navigation (not a `fetch`) to `https://yourdomain/api/v2/auth/subject/:provider?challenge=`, the PKCE challenge (S256) of a random verifier it keeps for the exchange, e.g. in `sessionStorage`. The browser goes back to `SUBJECT_OAUTH_RETURN_URL` with `?error=` at its end: the host's reason (e.g. `account_not_enabled`), `cancelled` or `provider_error`. Entra ID needs a single-tenant `ENTRA_TENANT_ID`. An accepted subject goes back with `?code=` instead: a one-time login code, valid 60 seconds, that the host's subject login action exchanges for the session token with `Api::SubjectLoginCode.redeem(code:, verifier:)`, with that `verifier`. See [ADR 0008](docs/adr/0008-oauth-sign-in-for-non-user-subjects.md).

### Register OAuth apps

Both are **web application** registrations: the flow runs on the server with a client secret, so no SPA platform and no JavaScript origins are needed. Full steps, the sign-in rules and every variable: [thecore AUTHENTICATION.md](https://github.com/gabrieletassoni/thecore/blob/master/docs/AUTHENTICATION.md).

#### Google

1. Go to [Google Cloud Console → Credentials](https://console.cloud.google.com/apis/credentials)
2. Create → OAuth 2.0 Client ID → Web application
3. Authorized redirect URIs: `https://yourdomain/auth/google/callback`
4. Note the Client ID and the Client secret

#### Microsoft Entra ID

1. Go to [portal.azure.com](https://portal.azure.com) → Microsoft Entra ID → App registrations → New registration
2. Supported account types: this organizational directory only (single tenant)
3. Redirect URI, platform **Web**: `https://yourdomain/auth/microsoft/callback`
4. Certificates & secrets → new client secret (copy the value at once)
5. API permissions: Microsoft Graph, delegated `openid`, `profile`, `email`, `User.Read`
6. Note: Application (client) ID, Directory (tenant) ID

### Environment variables

```plaintext
# Microsoft
ENTRA_CLIENT_ID=your-client-id
ENTRA_CLIENT_SECRET=your-client-secret
ENTRA_TENANT_ID=your-tenant-id

# Google
GOOGLE_CLIENT_ID=your-client-id.apps.googleusercontent.com
GOOGLE_CLIENT_SECRET=your-client-secret

# Sign-in of non-User subjects: the app the browser goes back to; unset = off
SUBJECT_OAUTH_RETURN_URL=https://app.example.com/#/

# JWT
SECRET_KEY_BASE=...
SESSION_TIMEOUT_IN_MINUTES=31

# Single session: "false" enables token blacklisting
ALLOW_MULTISESSIONS=true

# How browsers hold the session: legacy (default) or cookie, which needs CORS_ORIGINS with exact origins
THECORE_SESSION_MODE=legacy

# CORS (3.25.0): origins allowed on /api/*, /cable, /rails/active_storage/* and (3.25.2) the Active Storage
# routes under config.active_storage.routes_prefix (/blobs/*, /disk/*, /representations/* with prefix "/"); unset = any origin
CORS_ORIGINS=https://frontend.example.com,http://localhost:5173

# Largest v3 page[size] (3.25.0)
MODEL_DRIVEN_API_MAX_PAGE_SIZE=1000
```

Frontend env vars (example for Vite):

```plaintext
VITE_GOOGLE_CLIENT_ID=your-client-id
VITE_AZURE_CLIENT_ID=your-client-id
VITE_AZURE_TENANT_ID=your-tenant-id
VITE_API_URL=http://yourdomain/api/v2/auth/google_oauth2/callback
```

---

## API v2 — Plain JSON (Ransack)

### CRUD endpoints

All `ApplicationRecord` subclasses get these endpoints automatically:

| Method | Path | Action |
|---|---|---|
| GET | `/api/v2/:model` | Index (all records or paginated) |
| GET | `/api/v2/:model/:id` | Show |
| POST | `/api/v2/:model` | Create |
| PUT / PATCH | `/api/v2/:model/:id` | Update |
| DELETE | `/api/v2/:model/:id` | Destroy |
| PUT / PATCH | `/api/v2/:model/:id/multi` | Bulk update (comma-separated ids) |
| DELETE | `/api/v2/:model/:id/multi` | Bulk destroy |
| POST | `/api/v2/:model/search` | Search (Ransack, same params as GET index) |

### Search, filtering & pagination

Parameters work identically in query string (GET) and JSON body (POST search).

#### Pagination

| Param | Type | Effect |
|---|---|---|
| `page` | Integer | Page number |
| `per` | Integer | Records per page |
| `count` | any | Return `{ "count": N }` instead of records |

#### Field selection (`a` or `json_attrs`)

```json
{
  "a": {
    "only": ["id", "name"],
    "methods": ["computed_field"],
    "include": { "items": { "only": ["id", "code"] } }
  }
}
```

The client's options follow conventions (ADR 0006): `include` takes real associations only; secrets the model hides (a secret-named column left out of its default JSON, its `json_attrs[:except]` or `write_only_attributes`, e.g. Devise's `encrypted_password`) never come back, in v2, v3 or Ransack filters and sorts; `methods` serves what the model declares in `json_attrs[:methods]`, columns, associations, `<association>_ids`, and public methods written in the app or a thecore gem (not a model callback, not ending in `!`/`=`, no required arguments), which run read-only. Anything else is dropped from the response and logged; the response stays 200.

#### Ransack filtering (`q`)

```
q[field_predicate]=value
```

Common predicates: `_eq`, `_cont`, `_start`, `_end`, `_gt`, `_lt`, `_gteq`, `_lteq`, `_in`, `_present`, `_blank`.  
Sorting: `q[s]=field_name asc`.  
Cross-association: `q[user_email_end]=@example.com`.

#### Examples

```
# Paginated index
GET /api/v2/users?page=2&per=10

# Filter + sort + field selection
GET /api/v2/orders?q[total_price_gt]=50&q[s]=created_at desc&a[only][]=id&a[only][]=total_price

# Count only
GET /api/v2/users?q[active_eq]=true&count=true

# Array filter
GET /api/v2/products?q[status_in][]=new&q[status_in][]=refurbished
```

POST equivalent (preferred for complex queries):

```http
POST /api/v2/orders/search
Authorization: Bearer <jwt>
Content-Type: application/json

{
  "q": { "total_price_gt": 50, "s": "created_at desc" },
  "a": { "only": ["id", "total_price"] }
}
```

The response includes a `Content-Range` header: `model_name start-end/total`.

---

## API v3 — JSON:API

All responses follow the [JSON:API 1.0](https://jsonapi.org) specification. Send `Accept: application/vnd.api+json` and `Content-Type: application/vnd.api+json` on write requests.

### CRUD endpoints

| Method | Path | Action | Response |
|---|---|---|---|
| GET | `/api/v3/:model` | Index | `{ data: […], meta: { total: N } }` |
| GET | `/api/v3/:model/:id` | Show | `{ data: { id, type, attributes } }` |
| POST | `/api/v3/:model` | Create | `{ data: { … } }` — 201 Created |
| PATCH | `/api/v3/:model/:id` | Update | `{ data: { … } }` — 200 OK |
| DELETE | `/api/v3/:model/:id` | Destroy | 204 No Content |

### Filtering

```
GET /api/v3/articles?filter[title]=Hello
GET /api/v3/articles?filter[status]=published&filter[author_id]=42
```

Field names are validated against the model's `ransackable_attributes` whitelist. Unknown fields are silently ignored.

### Sorting

```
GET /api/v3/articles?sort=title           # ascending
GET /api/v3/articles?sort=-created_at     # descending
GET /api/v3/articles?sort=status,-title   # multi-field
```

Fields are validated against the model's `ransortable_attributes` (by default its `ransackable_attributes`, which leave out its hidden secrets). Unknown fields are silently ignored.

### Pagination

```
GET /api/v3/articles?page[number]=2&page[size]=10
```

Response includes `meta.total` with the full count:

```json
{
  "data": [ … ],
  "meta": { "total": 47 }
}
```

### Sparse fieldsets

Return only a subset of attributes per type:

```
GET /api/v3/articles?fields[articles]=title,published_at
```

Multiple types can be narrowed in a single request when sideloading:

```
GET /api/v3/roles/1?include=users&fields[roles]=name&fields[users]=email
```

### Sideloading (relationships)

Default sideloads are defined in the model's `json_attrs[:include]`. The client can override:

```
# Default sideloads from json_attrs[:include]
GET /api/v3/roles/1

# Explicit override — only sideload users
GET /api/v3/roles/1?include=users

# Suppress all sideloading
GET /api/v3/roles/1?include=
```

Sideloaded resources appear in a top-level `included` array per the JSON:API spec.

### Create / update request body

```http
POST /api/v3/articles
Content-Type: application/vnd.api+json
Authorization: Bearer <jwt>

{
  "data": {
    "type": "articles",
    "attributes": {
      "title": "My Article",
      "body": "Content here"
    }
  }
}
```

### JSON:API response example

```json
{
  "data": {
    "id": "1",
    "type": "articles",
    "attributes": {
      "title": "My Article",
      "body": "Content here",
      "published_at": "2026-06-08T10:00:00.000Z"
    }
  }
}
```

Attributes are driven by the model's `json_attrs` (minus `:id`, which is always the resource identifier). `methods:` entries become virtual attributes; `include:` entries produce relationship linkage and default sideloads.

---

## Custom Actions (v2 and v3)

Custom actions are dispatched by `Api::CustomActionDispatcher` in both v2 and v3. Responses are plain JSON (not JSON:API envelopes) in both versions. The bearer token must be sent via the `Authorization` header — embedding tokens in the action name is no longer supported.

### Pattern 1 — class method on the model

```ruby
class MyModel < ApplicationRecord
  # Called via: GET /api/v2/my_models?do=report
  #             GET /api/v3/my_models?do=report
  def self.custom_action_report(params)
    [{ total: count, params: params }, 200]
  end
end
```

### Pattern 2 — `NonCrudEndpoints` subclass (with OpenAPI docs)

Place in `app/models/endpoints/my_model.rb`:

```ruby
class Endpoints::MyModel < NonCrudEndpoints
  self.desc 'MyModel', :report, {
    get: {
      summary: "Monthly Report",
      tags: ["MyModel"],
      parameters: [
        { name: "month", in: "query", required: true, schema: { type: "integer" } }
      ],
      responses: {
        200 => { description: "Report data", content: { "application/json": { schema: { type: "object" } } } }
      }
    }
  }

  def report(params)
    [{ month: params[:month], data: [] }, 200]
  end
end
```

Routes for pattern 2 (same shape in v2 and v3):

```
GET    /api/v2/my_models/custom_action/report
GET    /api/v3/my_models/custom_action/report
GET    /api/v2/my_models/custom_action/report/:id
GET    /api/v3/my_models/custom_action/report/:id
POST / PUT / PATCH / DELETE also available in both versions
```

---

## JSON Serialisation DSL (`json_attrs`)

Each model can declare `self.json_attrs` to control the API response shape. In v2 this mirrors the Rails `as_json` API; in v3 the `[:only]` list drives the generated JSON:API serializer.

```ruby
class MyModel < ApplicationRecord
  cattr_accessor :json_attrs
  self.json_attrs = {
    only: [:id, :name, :status],      # attribute whitelist
    except: [:internal_notes],         # attribute blacklist (used when only: is absent)
    methods: [:computed_value],        # virtual attributes (callable on instance)
    include: {
      category: { only: [:id, :name] },
      tags:     { only: [:id, :label] }
    }
  }
end
```

**v2 behaviour**: `only`/`except`/`methods`/`include` are passed through Rails `as_json` on every response. Clients may override per-request via the `a` or `json_attrs` query/body parameter.

**v3 behaviour**:
- `only:` / `except:` — drive the generated JSON:API serializer's attribute list.
- `methods:` — each entry becomes a virtual attribute using `object.send(method)` (private methods are supported, consistent with Rails `as_json`).
- `include:` — each entry declares a relationship on the serializer and becomes a **default sideload**. The client can suppress or replace defaults with `?include=` (empty to suppress, comma-separated list to override).

When composing `json_attrs` across multiple concerns, use `ModelDrivenApi.smart_merge` to deep-merge without losing fields set by other concerns:

```ruby
self.json_attrs = ModelDrivenApi.smart_merge((json_attrs || {}), { only: [:id, :name] })
```

### Default `json_attrs` — no `Api::ModelName` concern required

A model doesn't need an explicit `Api::ModelName` concern just to get a working API shape.
`ModelDrivenApiDefaultJsonAttrs` is registered into
[`ThecoreBackendCommons::DefaultModuleRegistry`](../thecore_backend_commons/README.md#defaultmoduleregistry--shared-applicationrecordinherited-hook)
and automatically `include`d into every `ApplicationRecord` subclass as it's defined, setting
`self.json_attrs = { except: [] }` (every column, no `methods`, no sideloaded `include`) — the
simplest safe default. A model with its own `Api::ModelName` concern (or `ModelDrivenApiUser`/
`ModelDrivenApiRole`) is unaffected: that concern's `include` always runs after the default and
freely overrides or merges on top of it via `ModelDrivenApi.smart_merge`. Only a model with no
concern at all keeps the bare default.

---

## Raw SQL endpoint

Executes exactly one plain `SELECT` (CTEs included), sent by any authenticated user. PostgreSQL's own parser (`pg_query`) refuses several statements, `SELECT INTO`, `FOR UPDATE/SHARE`, any `INSERT/UPDATE/DELETE/MERGE` (also inside a CTE) and side-effect functions (`set_config`, advisory locks, large-object writes, `pg_sleep*`, `pg_notify`, backend signalling). The query runs in its own `READ ONLY` transaction with limits and is always rolled back. Errors never carry PostgreSQL's message.

| ENV | Default | |
|---|---|---|
| `RAW_SQL_STATEMENT_TIMEOUT` | `15s` | `SET LOCAL statement_timeout` |
| `RAW_SQL_LOCK_TIMEOUT` | `1s` | `SET LOCAL lock_timeout` |
| `RAW_SQL_WORK_MEM` | `16MB` | `SET LOCAL work_mem` |
| `RAW_SQL_TEMP_FILE_LIMIT` | `256MB` | `SET LOCAL temp_file_limit` (only when the app is superuser) |
| `RAW_SQL_MAX_QUERY_BYTES` | `102400` | longer queries are rejected (`query_too_large`) |
| `RAW_SQL_MAX_RESULT_BYTES` | `10485760` | larger results fail (`result_too_large`) |
| `RAW_SQL_ENFORCE` | `true` | `false`: a parser or size rejection (never `not_permitted`, `protection_reduced`, a timeout or failure, nor a query with a statement that is not a `SELECT`) is logged (`IntegrationLog` warning when the host has that model) and the query runs again the old way, as `thecore_raw` when protected, answering the same error bodies. A rollout switch for frontends not verified yet. |
| `RAW_SQL_ALLOW_REDUCED` | unset | `true`: run queries even when the `thecore_raw` protection is reduced (grants not applied). Unset, every query answers `protection_reduced` (3.25.0). |

Error body: `{ "error": "raw_sql_rejected" | "raw_sql_failed", "reason": "…", "sqlstate": "…" }` (`sqlstate` only for `query_error`). Reasons: `only_single_select`, `data_modifying_statement`, `locking_clause`, `function_not_allowed`, `syntax_error`, `query_too_large`, `not_permitted`, `protection_reduced`, `timeout`, `query_error`, `result_too_large`, `nested_transaction`. v2 answers every error with 400; v3 with 422, or 413 for `result_too_large`. A missing `query` is 400 `{ "error": "Query is required" }` in both.

**What the query can read** is decided by the database role `thecore_raw`, under which it runs (3.16.0): no access to `ldap_servers`, `thecore_settings`, `used_tokens`, `push_subscribers`, `subject_login_codes`, `action_mailbox_inbound_emails`, `integration_logs`, nor to any column whose name looks like a secret (`passw`, `secret`, `token`, `_key`, `crypt`, `salt`, `certificate`, `otp`, …), so `SELECT *` or `json_agg(u)` on `users` is refused (`not_permitted`): list the columns. Every other table stays readable. Views are readable only when created `WITH (security_invoker = true)`; materialized views are not. `rails thecore:db:raw_grants` (idempotent) rebuilds the role and its grants; it runs by itself at the end of `rails thecore:db:seed`, so at every deploy, and needs the app's database user to be superuser. Otherwise it only warns, and `raw/sql` refuses every query (`protection_reduced`) unless `RAW_SQL_ALLOW_REDUCED=true`: the log says so at every server boot, and `GET /api/v2|v3/info/raw_sql` (authenticated) answers `{ "protection": "reduced", "reasons": [...], "enforce": … }` instead of `"full"`.

### v2 — requires `result` key

```http
POST /api/v2/raw/sql
Authorization: Bearer <jwt>
Content-Type: application/json

{
  "query": "SELECT json_agg(r) AS result FROM (SELECT id, name FROM roles) r"
}
```

The query **must** return a `result` column (use `json_agg` or `jsonb_agg`).

### v3 — plain JSON array

```http
GET /api/v3/raw/sql?query=SELECT+id,title+FROM+articles+LIMIT+10
Authorization: Bearer <jwt>

POST /api/v3/raw/sql
Authorization: Bearer <jwt>
Content-Type: application/json

{ "query": "SELECT id, title FROM articles ORDER BY created_at DESC LIMIT 10" }
```

Returns rows directly as a JSON array — no `result` key, no JSON:API envelope. This is a deliberate exception to JSON:API compliance for the SQL escape hatch.

---

## Info endpoints (v2 and v3)

All info endpoints are available under both `/api/v2/info/` and `/api/v3/info/`. v3 clients can use a single base URL for auth, CRUD, and info.

| Endpoint | Auth | Description |
|---|---|---|
| `GET /info/version` | No | App version string |
| `GET /info/heartbeat` | Yes | Renews token, returns current user |
| `GET /info/ntp` | Yes | Server UTC time (client clock sync) |
| `GET /info/roles` | Yes | All roles |
| `GET /info/schema` | Yes | DB schema for models the user can read |
| `GET /info/dsl` | Yes | `json_attrs` DSL for each model |
| `GET /info/translations` | Yes | Full i18n tree (`?locale=en`; an unavailable locale answers `it`) |
| `GET /info/settings` | Yes | All `ThecoreSettings::Setting` values |
| `GET /info/raw_sql` | Yes | Whether `raw/sql` runs under the `thecore_raw` role: `{ protection: full\|reduced, reasons, enforce }` |
| `GET /info/swagger` | Yes (JWT or signed-in session) | OpenAPI 3.0 spec (alias: `/info/openapi`) |

The v2 and v3 swagger specs are different — v2 documents plain JSON CRUD + Ransack + search + bulk ops; v3 documents JSON:API envelopes + filter/sort/page params + 204 on delete.

---

## ActiveStorage file uploads (v2)

For models with `has_many_attached :assets`, use `multipart/form-data` — do not use JSON:

```javascript
const formData = new FormData();
formData.append('product[title]', title);
files.forEach(file => formData.append('product[assets][]', file));

// Do NOT set Content-Type manually — the browser sets the boundary
fetch('/api/v2/products', { method: 'POST', body: formData });
```

To delete attachments, pass the `ActiveStorage::Attachment` IDs via a virtual attribute:

```javascript
idsToRemove.forEach(id => formData.append('product[remove_assets][]', id));
fetch(`/api/v2/products/${id}`, { method: 'PATCH', body: formData });
```

---

---

## Web Push (VAPID) from a React client

This section is the complete integration guide for React apps that want to receive browser push notifications from a Thecore backend. The server-side setup (models, service, ActionCable channel) is documented in the [`thecore_backend_commons` README](../thecore_backend_commons/README.md#web-push-notifications-vapid).

### Prerequisites

1. Run `rails db:seed` on the backend — this generates the VAPID key pair automatically.
2. Set `vapid.contact_email` in RailsAdmin → Settings (e.g. `admin@yourapp.com`).
3. Your site must be served over **HTTPS** (required by the Push API in all browsers). `localhost` is exempt for development.

### Endpoint reference

All endpoints live under `/api/v2/push_subscribers/custom_action/`.

| Method | Path | Auth | Description |
|--------|------|------|-------------|
| `GET` | `vapid_public_key` | **No** | Returns the VAPID public key for `PushManager.subscribe` |
| `POST` | `subscribe` | Yes (JWT) | Registers or updates a push subscription for the current user |
| `POST` | `send_push` | Yes (JWT) + `can :create, PushMessage` | Creates a `PushMessage` and dispatches it to an active subscriber; the sender is the caller |
| `POST` | `broadcast_push` | Yes (JWT) + `can :broadcast_push, PushMessage` | Sends the same push to every active subscriber |
| `POST` | `acknowledge` | Yes (JWT), the recipient only | Marks a message as `received` and/or `read` (404 for someone else's) |

### Step 1 — Register a service worker

Create `public/sw.js` in your React app:

```javascript
// public/sw.js

self.addEventListener('push', event => {
  const data = event.data?.json() ?? {};
  event.waitUntil(
    self.registration.showNotification(data.title ?? 'Notification', {
      body: data.body,
      icon: data.icon ?? '/favicon.ico',
      data: { url: data.url },
    })
  );
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const url = event.notification.data?.url;
  if (url) {
    event.waitUntil(clients.openWindow(url));
  }
});
```

### Step 2 — Subscribe to push notifications

```javascript
// src/usePushSubscription.js
const API_BASE = process.env.REACT_APP_API_URL ?? '/api/v2';

// Convert a base64url string to a Uint8Array (required by PushManager)
function urlBase64ToUint8Array(base64String) {
  const padding = '='.repeat((4 - (base64String.length % 4)) % 4);
  const base64 = (base64String + padding).replace(/-/g, '+').replace(/_/g, '/');
  const raw = atob(base64);
  return Uint8Array.from([...raw].map(c => c.charCodeAt(0)));
}

// Convert a PushSubscription key to a base64url string (required by the backend)
function keyToBase64(subscription, key) {
  return btoa(String.fromCharCode(...new Uint8Array(subscription.getKey(key))));
}

export async function subscribeToPush(jwtToken) {
  // 1. Register service worker
  const registration = await navigator.serviceWorker.register('/sw.js');

  // 2. Fetch the VAPID public key (no auth needed)
  const res = await fetch(`${API_BASE}/push_subscribers/custom_action/vapid_public_key`);
  const { vapid_public_key } = await res.json();

  // 3. Subscribe via the Push API
  const subscription = await registration.pushManager.subscribe({
    userVisibleOnly: true,
    applicationServerKey: urlBase64ToUint8Array(vapid_public_key),
  });

  // 4. Register the subscription with the backend
  const registerRes = await fetch(
    `${API_BASE}/push_subscribers/custom_action/subscribe`,
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${jwtToken}`,
      },
      body: JSON.stringify({
        endpoint: subscription.endpoint,
        p256dh: keyToBase64(subscription, 'p256dh'),
        auth:   keyToBase64(subscription, 'auth'),
        user_agent: navigator.userAgent,
      }),
    }
  );

  const subscriber = await registerRes.json();
  // subscriber.id is the push_subscriber_id to use with ActionCable and send_push
  return subscriber;
}
```

Call this after the user logs in (a JWT is required for `subscribe`):

```javascript
import { subscribeToPush } from './usePushSubscription';

const subscriber = await subscribeToPush(jwtToken);
localStorage.setItem('push_subscriber_id', subscriber.id);
```

### Step 3 — Listen via ActionCable

Install the ActionCable client if you haven't already:

```bash
npm install @rails/actioncable
# or
yarn add @rails/actioncable
```

```javascript
// src/usePushChannel.js
import { createConsumer } from '@rails/actioncable';

const WS_URL = process.env.REACT_APP_WS_URL ?? 'ws://localhost:3000/cable';

export function connectPushChannel(jwtToken, subscriberId, onMessage) {
  // The JWT token is passed as a query parameter so the ActionCable
  // connection.rb can authenticate the WebSocket handshake.
  const consumer = createConsumer(`${WS_URL}?token=${jwtToken}`);

  const subscription = consumer.subscriptions.create(
    { channel: 'PushNotificationChannel', subscriber_id: subscriberId },
    {
      received(data) {
        // data is a PushMessage serialised as JSON:
        // { id, title, body, url, icon, sent_at, received_at, read_at }
        onMessage(data);
      },
      connected() {
        console.log('[PushNotificationChannel] connected');
      },
      disconnected() {
        console.log('[PushNotificationChannel] disconnected');
      },
    }
  );

  // Return a cleanup function
  return () => {
    subscription.unsubscribe();
    consumer.disconnect();
  };
}
```

Use it in a React component or hook:

```javascript
import { useEffect } from 'react';
import { connectPushChannel } from './usePushChannel';

function App() {
  const jwtToken = localStorage.getItem('token');
  const subscriberId = localStorage.getItem('push_subscriber_id');

  useEffect(() => {
    if (!jwtToken || !subscriberId) return;

    const disconnect = connectPushChannel(jwtToken, subscriberId, message => {
      console.log('New push message via ActionCable:', message);
      // Optionally acknowledge receipt immediately
      acknowledgeMessage(jwtToken, message.id, { received: true });
    });

    return disconnect; // cleanup on unmount
  }, [jwtToken, subscriberId]);
}
```

> **Tip:** use `user_id` instead of `subscriber_id` if you want to receive messages across all active subscriptions for the current user (e.g. multiple tabs):
> ```javascript
> { channel: 'PushNotificationChannel', user_id: currentUserId }
> ```

### Step 4 — Acknowledge receipt and read

```javascript
// src/pushApi.js
const API_BASE = process.env.REACT_APP_API_URL ?? '/api/v2';

export async function acknowledgeMessage(jwtToken, messageId, { received = false, read = false } = {}) {
  const res = await fetch(
    `${API_BASE}/push_subscribers/custom_action/acknowledge`,
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${jwtToken}`,
      },
      body: JSON.stringify({
        push_message_id: messageId,
        received,
        read,
      }),
    }
  );
  return res.json();
  // Response: { id, title, body, url, icon, sent_at, received_at, read_at, ... }
}
```

Call `received: true` as soon as the message arrives via ActionCable. Call `read: true` when the user opens or dismisses it. Fields are set only once — a second call with the same flag is a no-op (idempotent).

### Step 5 — Send a push from the backend (optional)

Normally the backend triggers pushes from jobs or model callbacks. If you need to trigger a push from a privileged frontend (e.g. an admin panel), use `send_push`:

```javascript
export async function sendPush(jwtToken, { subscriberId, title, body, url, icon }) {
  const res = await fetch(
    `${API_BASE}/push_subscribers/custom_action/send_push`,
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${jwtToken}`,
      },
      body: JSON.stringify({
        push_subscriber_id: subscriberId,
        title,
        body,
        url,   // optional
        icon,  // optional
      }),
    }
  );
  if (!res.ok) {
    const err = await res.json();
    throw new Error(err.error ?? `HTTP ${res.status}`);
  }
  return res.json(); // PushMessage record
}
```

### Full flow summary

```
React app                         Thecore backend
    │                                   │
    │── GET vapid_public_key ──────────►│  (no auth)
    │◄── { vapid_public_key: "..." } ───│
    │                                   │
    │  navigator.serviceWorker.register('/sw.js')
    │  registration.pushManager.subscribe({ applicationServerKey })
    │                                   │
    │── POST subscribe ────────────────►│  creates/updates PushSubscriber
    │◄── { id: 42, endpoint, ... } ─────│
    │                                   │
    │  createConsumer(wsUrl?token=jwt)  │
    │── WS upgrade ────────────────────►│  PushNotificationChannel#subscribed
    │◄── stream: push_notifications_subscriber_42
    │                                   │
    │  [backend dispatches push]        │
    │◄── Web Push payload (sw.js) ──────│  Webpush.payload_send via VAPID
    │  showNotification(title, body)    │
    │                                   │
    │◄── ActionCable data ──────────────│  PushNotificationChannel.broadcast_to
    │  onMessage(data)                  │
    │                                   │
    │── POST acknowledge (received) ───►│  message.received_at = now
    │── POST acknowledge (read) ────────►│  message.read_at = now
```

### Handling subscription expiry

Push service endpoints expire (the push provider returns HTTP 410). The backend automatically calls `subscriber.expire!` when this happens, but the client needs to re-subscribe on the next boot:

```javascript
export async function ensureSubscription(jwtToken) {
  // Re-subscribe unconditionally — subscribe_for upserts on endpoint,
  // so re-registering the same browser is always safe and clears expired_at.
  const sub = await subscribeToPush(jwtToken);
  localStorage.setItem('push_subscriber_id', sub.id);
  return sub;
}
```

### Permissions check

Before calling `subscribeToPush`, check that the browser supports push and the user has granted permission:

```javascript
export async function requestPushPermission() {
  if (!('serviceWorker' in navigator) || !('PushManager' in window)) {
    console.warn('Web Push not supported in this browser');
    return false;
  }
  const permission = await Notification.requestPermission();
  return permission === 'granted';
}
```

---

## License

MIT
