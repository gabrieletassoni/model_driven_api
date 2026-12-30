# frozen_string_literal: true

# The OmniAuth stack of the non-User subjects' sign-in, apart from the Users' (Api::SubjectOauth, ADR 0008).
if Api::SubjectOauth.enabled?
  Rails.application.config.middleware.use(OmniAuth::Builder) { Api::SubjectOauth.register_providers(self) }
  # After every initializer, the host's included: one of them may set a failure handler.
  Rails.application.config.after_initialize { Api::SubjectOauth.handle_failures! }
end
