# Behaviour inventory: model_driven_api

- **ATOM**: model_driven_api, release line 3 (3.22.0)
- **Last full audit**: none
- **Seams**: API v2 CRUD and search (not drafted) · API v3 JSON:API (not drafted) · Authentication and JWT (not drafted) · WebSocket JWT decoder registration (not drafted) · Custom actions and PushSubscriber endpoints (not drafted) · raw/sql (not drafted) · info and OpenAPI (not drafted) · Serialization options and hidden secrets (not drafted) · Boot-time invariants (UTC, migrations) (not drafted)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `MDA-`, to
confirm with the first draft). Inventory, tests and code change in the same commit.

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (model_driven_api#9, 2026-12-07) per thecore ADR 0014.

| guard | seam | kind | action |
| --- | --- | --- | --- |
| thecore_backend_commons' `ThecoreBackendCommons.jwt_decoder` (its old `defined?(::JsonWebToken)` probe) | WebSocket JWT decoder registration | B | this gem fills the extension point: `lib/model_driven_api/engine.rb` initializer `register_jwt_decoder` sets `JsonWebToken.decode` (3.21.1, released as a pair with thecore_backend_commons 3.17.0); tested in `test/channels/application_cable/connection_test.rb` |
| `lib/safe_sql_executor.rb` `defined?(::IntegrationLog)` | raw/sql | C | host contract: the host's `IntegrationLog` with `create!(severity:, description:, data:)` (MyApp's model); stub in `test/dummy/app/models/integration_log.rb`, present and absent cases tested in `test/requests/api/raw_sql_test.rb` |
| `app/controllers/api/v2/application_controller.rb` `"Authorize#{header}".constantize` for each `Settings.ns(:security).allowed_authorization_headers` | Authentication and JWT | C | host contract: each header named in the setting needs an `Authorize<Header>` command class (`.call(request)`, a SimpleCommand) provided by the host or a downstream ATOM (thecore-example-overrides' machine-to-machine token); the setting is empty by default |
| `respond_to?(:json_attrs)`, `respond_to?(:creation_key)`, `respond_to?(:write_only_attributes)` on the requested model | API v2 CRUD, Serialization options | C | host contract: the class-level DSL a host model may declare (`json_attrs`, `creation_key`; `write_only_attributes` from thecore_auth_commons); absent means the defaults |
| thecore_auth_commons' `LdapServer.ransackable_attributes` (`defined?(super)`, its Optional integration with Ransack) | Serialization options and hidden secrets | A | decided here: the rule already lives in this gem, which loads Ransack. `ModelDrivenApiApplicationRecord.ransackable_attributes` drops `Api::HiddenSecrets.for(model)`, which includes every `write_only_attributes` name, so `admin_password` is not ransackable without thecore_auth_commons' override (tested on a model declaring only `write_only_attributes`, `test/lib/api/hidden_secrets_test.rb`). thecore_auth_commons can delete its override in its next release with no pairing: it does not depend on this gem, and without Ransack nothing calls `ransackable_attributes` |
| `config/initializers/knock.rb` (commented-out Knock setup) | none | D | deleted at the adoption: no host loads Knock |

Not integrations: `Api::ModelResolver`'s `safe_constantize` and `class_exists?` (`rescue NameError`) resolve the model named by the request path (the gem's core job, any host model); `wrap_parameters` `respond_to?` and `defined?(::Rails::Server)` are Rails framework probes.
