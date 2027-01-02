# model_driven_api

A Rails engine that auto-generates a versioned REST API by introspecting ActiveRecord models at runtime. Host apps get a full CRUD + auth API with zero per-model boilerplate.

## Language

### API surface

**Resource**:
An ActiveRecord model exposed through the auto-generated API. The engine discovers Resources at runtime — no explicit registration required.
_Avoid_: endpoint, entity, object

**json_attrs**:
A class-level hash on a Resource model (keys: `:only`, `:except`, `:methods`, `:include`) that controls which attributes and associations are serialized. Clients can override it per-request via the `a` or `json_attrs` query param.
_Avoid_: serialization config, field whitelist

**SQL Escape Hatch**:
A GET and POST endpoint (`/api/vN/raw/sql`) that executes a caller-supplied SELECT query directly against the database, bypassing the Resource abstraction. Used when ActiveRecord-generated queries are insufficient for performance-critical reads. Authentication required; exactly one plain SELECT, checked by PostgreSQL's parser and run in a read-only, always rolled-back transaction with limits. Returns plain JSON in both API v2 and API v3 — a deliberate exception to JSON:API compliance in v3.
_Avoid_: raw endpoint, raw SQL endpoint, direct SQL

**Custom Action**:
A non-CRUD operation attached to a Resource, declared either as a class method (`Model.custom_action_foo`) or via a `NonCrudEndpoints` subclass. Custom Actions are escape-hatch territory; they return plain JSON, not a JSON:API envelope.
_Avoid_: custom endpoint, action, hook

**NonCrudEndpoints**:
A base class (`< NonCrudEndpoints`) for grouping Custom Actions per Resource in `app/models/endpoints/`. One subclass per Resource, placed in the host app.
_Avoid_: endpoint class, action class

**API subject**:
A party that is not a `User` (an Employee, a customer, a supplier) with its own API session (`Api::SubjectSession`, ADR 0007). The host configures which records are subjects. It reaches only Subject actions, Subject login actions and the info endpoints listed in `Api::SubjectSession.info_actions`; never CRUD, never CanCanCan.
_Avoid_: guest user, external user

**Subject action**:
A Custom Action of a `NonCrudEndpoints` subclass declared with `subject_action`: it runs only with a valid subject session token, receives the subject id in `params[Api::SubjectSession.id_param]` and renews the token in the `Token` header.
_Avoid_: employee action (the host's name for it), public action

**Subject login action**:
A public Custom Action declared with `subject_login_action` that starts a subject session (e.g. an OTP exchange), handing the token out through `params[:response_headers]`.
_Avoid_: login endpoint

**Login code**:
The one-time code, valid 60 seconds, an API subject's accepted OAuth sign-in goes back to the app with (`Api::SubjectLoginCode`, ADR 0008); a Subject login action exchanges it, with the verifier of the challenge the app started with, for the session token.
_Avoid_: authorization code (the provider's), OTP, token

**Session mode**:
How browsers hold a User's session on one installation: *cookie* (the backend sets an `HttpOnly` cookie that scripts cannot read) or *legacy* (the frontend stores the token itself). An installation has exactly one. Clients that are not browsers hold a token in either mode.
_Avoid_: storage mode, token mode

**Registered device**:
A terminal an admin has registered to sign in by itself, with no one typing credentials. It proves who it is with a key that never leaves it, acts as a technical, non-admin User, and is revoked on its own. Not a machine token, which belongs to server integrations.
_Avoid_: autologin, kiosk user, trusted device

**Device registration code**:
The one-time, short-lived code an admin creates for a Registered device and that is entered on the terminal to register its key.
_Avoid_: Login code (a subject's OAuth sign-in), pairing token, OTP

### API versioning

**API v2**:
The existing auto-generated REST API at `/api/v2/`. Uses plain JSON responses, Ransack for filtering, and `json_attrs` for serialization shape.

**API v3**:
The JSON:API-compliant API at `/api/v3/`. Shares auth and authz with v2 but uses JSON:API response envelopes, a Serializer Factory, and JSON:API-native query params (filter/sort/page).
_Avoid_: new API, v3 API

### Serialization

**Serializer Factory**:
The engine mechanism that generates a named `Api::V3::ModelSerializer` class lazily on first request, derived from the Resource's `json_attrs`. Host apps can override by defining the class explicitly before first request.
_Avoid_: auto-serializer, dynamic serializer

### Querying

**JSON:API-native params**:
The query parameter conventions used in API v3: `?filter[field]=value` for filtering, `?sort=field,-other` for ordering, `?page[number]=N&page[size]=N` for pagination. Filter fields are validated against the Resource's `ransackable_attributes` whitelist.
_Avoid_: JSON:API query params, v3 params

### Deep modules (architectural)

**ResourceAttributeSet**:
A value object (`Struct`) that resolves a Resource's `json_attrs` (`only:`/`except:`/`methods:`/`include:`) into a single named struct. Created via `Api::ResourceAttributeSet.for(model_class)`. The single source of truth for attribute resolution — used by both the Serializer Factory and the OpenAPI generator.
_Avoid_: attribute config, field resolver

**ModelResolver**:
A plain Ruby class (`Api::ModelResolver`) that resolves the `@model` constant from request params. Raises `Api::ModelResolver::NotFound` when a class is found but is not an ActiveRecord model. Returns `nil` (no exception) when no class can be resolved — allowing model-less controllers (e.g. info endpoints) to continue.
_Avoid_: model lookup, controller model extraction

**CustomActionDispatcher**:
A plain Ruby class (`Api::CustomActionDispatcher`) that detects and dispatches Custom Action requests (`?do=` or `/custom_action/` URL patterns) from both v2 and v3 controllers. Returns `false` when no Custom Action is detected, or `[true, body, status]` when dispatched. Bearer tokens are read from the `Authorization` header only.
_Avoid_: custom action handler, action dispatcher

**OpenApiGenerator**:
A family of plain Ruby classes (`Api::OpenApi::Base`, `V2`, `V3`) that generate OpenAPI 3.0 path objects. `Base` holds shared type helpers. `V2#generate` produces v2-accurate paths; `V3#generate` produces v3-accurate paths with JSON:API schemas. Called from the info controllers — the controllers own the outer spec envelope, the generators own the paths.
_Avoid_: swagger generator, OpenAPI builder
