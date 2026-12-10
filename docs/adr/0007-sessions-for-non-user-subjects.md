# Sessions for non-User API subjects

Some thecore apps must let a party that is not a `User` (an Employee, a customer, a supplier) call
a few API actions: MyBooking's Employees log in with an email OTP and then reach only their own
data. Built first in a host app (Bancolini MyShop, spec private ticket 6645, host ADR 0001) and extracted here
(model_driven_api#11), since the seam is `Api::V2::ApplicationController`.

## Decision

- **One subject kind per app, configured by the host or an ATOM above this one**:
  `Api::SubjectSession.finder = ->(id) { Employee.find_by(id: id) }`. Subject sessions are off
  while no finder is set. This gem never names the subject's class.
- **Its own token**: a JWT (HS256) signed with a key derived from `secret_key_base` for this purpose
  only (`Api::SubjectSession.key_purpose`), carrying the subject id in `sub` and no `user_id`. It
  fails `JsonWebToken`'s signature check, so it never authenticates as a User, and a User's JWT is
  never a subject's. It expires after `SESSION_TIMEOUT_IN_MINUTES`, like a User's.
- **Subject actions**: a `NonCrudEndpoints` subclass declares them with `subject_action :name`.
  They skip the User's JWT and CanCan like public actions, but answer 401 without a valid subject
  token. The subject id reaches the action as `params[Api::SubjectSession.id_param]` (default
  `:current_subject_id`); a value the client sends under that name is always dropped. Every answer
  renews the token in the `Token` header (sliding session). No CanCanCan for subjects: the action
  scopes its rows itself.
- **Subject login actions** (`subject_login_action :name`) are public actions that start a session
  (an OTP exchange): they hand out the token by setting `params[:response_headers]` to
  `{ "Token" => Api::SubjectSession.issue(subject) }`. An endpoint may set only `Token` that way, and
  a client-sent `response_headers` is dropped before the action runs.
- **CORS**: every subject-facing answer carries `Access-Control-Allow-Headers`
  (`Api::SubjectSession.cors_allow_headers`, default `Authorization, Content-Type`), set before
  authentication so refusals carry it too. Rack::Cors still answers the preflight.
- **Info endpoints**: those in `Api::SubjectSession.info_actions` (default `ntp`, the server clock
  a frontend needs) accept a subject token besides a User's, renewing it; without a valid subject
  token they authenticate the User as before. Every other info endpoint stays User-only.
- **Refusals of a valid session** (model_driven_api#12): a valid subject token on any other path is
  never answered 401, which its client would read as an expired session. Once the User
  authentication has refused the request, it gets 403 where the path serves Users (a routed info
  endpoint, a custom action the dispatcher can dispatch, a concrete model's CRUD) and 404 where it
  serves nothing. The token is not renewed. A missing, expired or forged token still gets 401.

## Considered options

- **Make the subject a `User` with a role**: rejected. A subject would get CanCanCan abilities,
  RailsAdmin and every CRUD route by mistake, and a host's `users` table would fill with people who
  never sign in with a password.
- **A claim in `JsonWebToken`'s token** (`subject_type`): rejected. Every check on the User path
  would have to refuse it; a forgotten one turns a subject into a User. A separate key fails closed.
- **Several subject kinds at once**: not needed by any host yet; one finder keeps the token free of
  a type claim. A second kind would add one.

## Consequences

- After a `secret_key_base` rotation subject tokens are invalid (no previous-key fallback, unlike
  `JsonWebToken`): subjects log in again.
- `NonCrudEndpoints.forget_subject_action` undoes a declaration, for tests that declare probes.
