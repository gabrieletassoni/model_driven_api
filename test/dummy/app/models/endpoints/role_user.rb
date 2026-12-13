# frozen_string_literal: true

# A sample custom-action endpoint (MDA-074: it used to ship with the gem as Endpoints::TestApi, so
# every host served it). GET /api/v2/role_users/custom_action/ping answers {"pong": <params.x>}; the
# desc block is its OpenAPI documentation, never a validation (MDA-073).
module Endpoints
  class RoleUser < NonCrudEndpoints
    desc 'RoleUser', :ping, {
      get: {
        summary: 'Sample custom action',
        parameters: [{ name: 'x', in: 'query', required: false, schema: { type: 'string' } }],
        responses: { 200 => { description: 'The x parameter back' } }
      }
    }

    def ping(params)
      [{ pong: params[:x] }, 200]
    end
  end
end
