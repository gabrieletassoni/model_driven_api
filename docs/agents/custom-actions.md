# Custom actions

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (custom actions in v2 and v3, public actions, PushSubscriber custom endpoints). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## Custom actions — v2 and v3

Two patterns are supported, dispatched by `Api::CustomActionDispatcher.call(model, params, request)` (called from `check_for_custom_action` in both v2 and v3 controllers):

**Pattern 1 — class method on the model:**
```ruby
def self.custom_action_my_action(params)
  [{ result: "ok" }, 200]
end
```
Triggered via `GET /api/v2/my_model?do=my_action`, `GET /api/v3/my_model?do=my_action`, or with `/:id`.

**Pattern 2 — `NonCrudEndpoints` subclass:**
```ruby
class Endpoints::MyModel < NonCrudEndpoints
  self.desc 'MyModel', :my_action, { get: { ... openapi schema ... } }
  def my_action(params)
    [{ result: "ok" }, 200]
  end
end
```
Triggered via `GET /api/v2/my_model/custom_action/my_action` or `GET /api/v3/my_model/custom_action/my_action`, with optional `/:id`.

Place endpoint files in `app/models/endpoints/model_name.rb` in the host app.

Custom action responses in v3 are plain JSON (not JSON:API envelopes) — the dispatcher serializes via `body.to_json(json_attrs)` before returning.

**What is an action (3.25.0, #20).** A public method the endpoint class, an endpoint superclass or a module they include defines (`NonCrudEndpoints.action?`; zpl_management adds printer actions by `include`); `to_json`, `result=`, `instance_variables`... are not actions. An unknown action answers 404 `{"error":"Not found"}`. `self.desc` is OpenAPI documentation only: there is no `validate_request` (removed). `?do=<name>-<token>` dispatches `<name>` (machine clients; the token is AuthorizeMachine2Machine's). The gem ships no sample endpoint (`Endpoints::TestApi` removed; the Dummy app has `Endpoints::RoleUser#ping`).

**Authorization switch (3.25.0, MDA-059).** With the setting `security.authorize_custom_actions` = `true` (default off/unset), every custom action that is neither a public one on its `/custom_action/` route nor a subject action first runs `authorize! :<action_name>, @record || @model` (both `/custom_action/` and `?do=`), so the host's abilities must grant e.g. `can :worked_hours, TimeTable`. Turn it on per host only after its abilities cover every action its frontends call (list in the host batch brief) and the frontend developer confirmed. Off, the `/custom_action/` form runs no CanCan check and each action authorizes itself (`?do=` still gets the CRUD action's check).

**Public (unauthenticated) actions** — to declare that a `NonCrudEndpoints` action does not require a JWT token, call `public_action :action_name` in the class body:
```ruby
class Endpoints::MyModel < NonCrudEndpoints
  public_action :my_public_action   # no token required for this action
  self.desc 'MyModel', :my_public_action, { get: { ... } }
  def my_public_action(params)
    [{ result: "ok" }, 200]
  end
end
```
`ApplicationController#authenticate_request` checks `NonCrudEndpoints.public_action?(model, action)` and skips token validation for registered public actions. The `Endpoints::<Model>` class is force-loaded (via `safe_constantize`, in `endpoint_model_name`, once per request) before the check so declarations are visible even on first request. The name is the resolved model's, from the route only (MDA-166), so the registry asked is always that of the endpoint dispatched. That runs before authentication on a path segment; it is safe because ActiveSupport never falls back to a top-level constant, so `Endpoints::String` is nil. A missing endpoint is nil; an error raised inside an existing endpoint file is not swallowed. The subject-session half of the request pipeline (before_actions, `authenticate_subject`, Token renewal) lives in the `ApiSubjectSessionRequests` concern (`lib/concerns/api_subject_session_requests.rb`), included by `Api::V2::ApplicationController`. CanCan authorization is also skipped for public actions. `params[:current_user_id]` is nil for these calls (a client's value is dropped before every custom action, 3.25.0, MDA-062) — do not call `User.find(params[:current_user_id])` in a public action.

## Subject actions — sessions for non-User API subjects (ADR 0007, model_driven_api#11)

A host (or an ATOM above this one) that lets a non-User party call some actions configures the subject once, e.g. in an initializer:

```ruby
Api::SubjectSession.finder = ->(id) { Employee.find_by(id: id) }   # required: off while nil
Api::SubjectSession.id_param = :current_employee_id                 # default :current_subject_id
Api::SubjectSession.key_purpose = "myapp employee session token"     # derives the signing key
# Api::SubjectSession.info_actions (default %w[ntp]), .cors_allow_headers ("Authorization, Content-Type")
```

and declares the actions on its endpoints:

```ruby
class Endpoints::Employee < NonCrudEndpoints
  subject_login_action :verify_otp   # public, starts the session
  subject_action :packages           # needs the subject token

  def verify_otp(params)
    employee = ... # the host's check
    params[:response_headers] = { "Token" => Api::SubjectSession.issue(employee) }
    [{ id: employee.id }, 200]
  end

  def packages(params)
    employee = ::Employee.find(params[:current_employee_id])  # scope rows yourself: no CanCan
    ...
  end
end
```

`Api::V2::ApplicationController` (v3 too) then: answers 401 to a subject action without a valid subject token (a User's JWT included); sets the subject id param, dropping the client's value; renews the token in `Token`; puts `Access-Control-Allow-Headers` on every answer of a subject or subject login action, set before authentication so refusals carry it. `params[:response_headers]` set by any custom action is applied after it runs, `Token` only, except to a User's browser in cookie mode (MDA-160); a client-sent `response_headers` is dropped first. `info/ntp` (the `info_actions`) also answers a valid subject token, renewing it; otherwise it authenticates the User as before. A subject token never authenticates as a User anywhere. Tests declaring a probe action undo it with `Endpoints::X.forget_subject_action :name`.

## OAuth sign-in for subjects (ADR 0008, model_driven_api#47)

On when `SUBJECT_OAUTH_RETURN_URL` (the app's address, e.g. `https://app.example.com/#/`) is set at boot, with the providers of the Users' OAuth. The host says who may enter:

```ruby
# [:ok, subject], or [reason]: the code the app reads in ?error=
Api::SubjectSession.oauth_resolver = ->(email:) { EmployeeOauthEligibility.resolve(email) }
```

`Api::SubjectOauth` (`lib/api/subject_oauth.rb`) registers a second OmniAuth stack under `/auth/subject` (`config/initializers/subject_oauth.rb`); `Api::V2::Auth::SubjectOauthController` answers its start, its callback and its failures. The start, `GET /api/v2/auth/subject/:provider?challenge=`, leaves the app's challenge (S256) in the session and answers a page that submits the POST OmniAuth wants, with Rails' CSRF token (omniauth-rails_csrf_protection); its CSP is its own, so change script and hash together (`START_SCRIPT`). Everything else is a redirect to the return URL: the host's reason, `account_not_enabled` (no email claim, or no answer from the host), `cancelled`, `provider_error`. An accepted subject goes back with `?code=`, a one-time login code (60 seconds) bound to the challenge in `session[Api::SubjectOauth::CHALLENGE_KEY]`, `provider_error` without one. OmniAuth's failure handler is global: ours wraps Devise's and takes only its own stack's failures. Tests: `SubjectOauthProbe`, `LoginCodeProbe` (`test/support/`).

The host exchanges the code in a subject login action of its own, one refusal for every reason:

```ruby
def exchange_login_code(params)
  employee = Api::SubjectLoginCode.redeem(code: params[:code], verifier: params[:verifier])
  return [{ error: "login_code_invalid" }, 422] unless employee

  params[:response_headers] = { "Token" => Api::SubjectSession.issue(employee) }
  [{ id: employee.id }, 200]
end
```

`Api::SubjectLoginCode` (`lib/api/subject_login_code.rb`, autoloaded) is deliberately not an `ApplicationRecord`: never move it to `app/models`, where CRUD, OpenAPI and RailsAdmin would list it.

## PushSubscriber custom endpoints (`app/models/endpoints/push_subscriber.rb`)

| Endpoint | Description |
|---|---|
| `GET vapid_public_key` | Public — returns VAPID public key |
| `POST subscribe` | Registers/updates a `PushSubscriber` for the current user (no ability needed); the answer leaves out `p256dh`/`auth`, write-only (`ModelDrivenApiPushSubscriber.write_only_attributes`, 3.25.0) |
| `POST send_push` | Needs `can :create, PushMessage` (403 otherwise, 3.25.0, #21); the sender is always the caller (a client `sender_user_id` is ignored). Creates and dispatches push notification(s). Accepts `push_subscriber_id` (single, sync dispatch) or `push_subscriber_ids` array (bulk, async via `PushDispatchJob`). Bulk uses `insert_all` for performance and enqueues one `PushDispatchJob` per valid subscriber. Response: single → `PushMessage` JSON; bulk → `{ created: [...], failed: [...invalid_ids] }`. |
| `POST broadcast_push` | Needs `can :broadcast_push, PushMessage` (403 otherwise, 3.25.0, #21). Sends same push to **all** active subscribers (`expired_at IS NULL`). Uses `insert_all` + one `PushDispatchJob` per subscriber (async). Optional params: `message_type` (default `"communication"`), `url`, `icon`. `sender_user_id` set from `current_user_id`. Response: `{ enqueued: N }`. |
| `POST acknowledge` | Marks a `PushMessage` as `received_at` / `read_at`, only for its recipient (the subscriber's user); anyone else gets 404 (3.25.0) |

An unexpected error in `send_push`/`broadcast_push` answers 500 `{"error":"Push could not be sent"}`; the exception is logged with `params[:request_id]` (every custom action receives it).

**Serialization note**: `send_push` and `acknowledge` pre-serialize the response with `PushMessage.json_attrs` (not `PushSubscriber.json_attrs`) to avoid `NoMethodError` on `user` — `PushMessage` has `sender`, not `user`.
