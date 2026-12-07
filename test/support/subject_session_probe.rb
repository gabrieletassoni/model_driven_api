# frozen_string_literal: true

# The probe a subject-session request test runs against (model_driven_api#11): Role stands in for
# the subject (the Dummy app has no host models) and Endpoints::Role is a probe endpoint with a
# subject action (whoami), a subject login action (sign_in) and a User-only action (user_only).
module SubjectSessionProbe
  extend ActiveSupport::Concern

  included do
    include ActiveSupport::Testing::TimeHelpers
    include G3Helpers

    setup { install_subject_probe }
    teardown { remove_subject_probe }
  end

  # Built afresh in each setup and never assigned to a constant of its own first: Ruby names an
  # anonymous class after the first constant it lands in, and the registries key on that name.
  def probe_endpoint
    Class.new(NonCrudEndpoints) do
      def whoami(params) = [{ id: params[:current_role_id] }, 200]

      # Opens a session for the Role named in the request, as an OTP exchange would after its
      # check, and lets the client try to smuggle other response headers through.
      def sign_in(params)
        role = ::Role.find_by(name: params[:name])
        return [{ error: 'invalid_credentials' }, 422] unless role

        params[:response_headers] = { 'Token' => Api::SubjectSession.issue(role), 'X-Other' => '1' }
        [{ id: role.id }, 200]
      end

      def user_only(params) = [{ user: params[:current_user_id] }, 200]
    end
  end

  def install_subject_probe
    Api::SubjectSession.finder = ->(id) { Role.find_by(id: id) }
    Api::SubjectSession.id_param = :current_role_id
    @unstub = stub_endpoint(:Role, probe_endpoint)
    Endpoints::Role.subject_action :whoami
    Endpoints::Role.subject_login_action :sign_in
    @subject_role = Role.create!(name: "subject-#{SecureRandom.hex(3)}")
  end

  def remove_subject_probe
    Endpoints::Role.forget_subject_action :whoami
    Endpoints::Role.forget_subject_action :sign_in
    @unstub.call
    Api::SubjectSession.finder = nil
    Api::SubjectSession.id_param = :current_subject_id
  end

  def probe_path(version = 'v2') = "/api/#{version}/roles/custom_action/whoami"

  def login_path = '/api/v2/roles/custom_action/sign_in'

  def bearer(token) = { 'Authorization' => "Bearer #{token}" }

  def expiry_of(token) = JWT.decode(token, nil, false).first['exp']
end
