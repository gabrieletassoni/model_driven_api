require "rails_helper"

# Custom actions for a non-User API subject (model_driven_api#11). An endpoint declares subject
# actions (reached only with a subject session token) and subject login actions (public actions
# that start a subject session, e.g. an OTP exchange). The dummy app has no host models, so Role
# stands in for the subject and Endpoints::Role is a probe endpoint declared here.
RSpec.describe "API subject actions", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:subject_role) { Role.create!(name: "subject-#{SecureRandom.hex(3)}") }
  let(:probe_path) { "/api/#{version}/roles/custom_action/whoami" }
  let(:login_path) { "/api/#{version}/roles/custom_action/sign_in" }
  let(:version) { "v2" }

  before do
    Api::SubjectSession.finder = ->(id) { Role.find_by(id: id) }
    Api::SubjectSession.id_param = :current_role_id
    stub_const("Endpoints::Role", Class.new(NonCrudEndpoints) do
      def whoami(params) = [{id: params[:current_role_id]}, 200]

      # Opens a session for the Role named in the request, as an OTP exchange would after its
      # check, and lets the client try to smuggle other response headers through.
      def sign_in(params)
        role = ::Role.find_by(name: params[:name])
        return [{error: "invalid_credentials"}, 422] unless role

        params[:response_headers] = {"Token" => Api::SubjectSession.issue(role), "X-Other" => "1"}
        [{id: role.id}, 200]
      end

      def user_only(params) = [{user: params[:current_user_id]}, 200]
    end)
    Endpoints::Role.subject_action :whoami
    Endpoints::Role.subject_login_action :sign_in
  end

  after do
    Endpoints::Role.forget_subject_action :whoami
    Endpoints::Role.forget_subject_action :sign_in
    Api::SubjectSession.finder = nil
    Api::SubjectSession.id_param = :current_subject_id
  end

  def bearer(token) = {"Authorization" => "Bearer #{token}"}

  def expiry_of(token) = JWT.decode(token, nil, false).first["exp"]

  %w[v2 v3].each do |api_version|
    context "on #{api_version}" do
      let(:version) { api_version }

      it "runs a subject action with the token's subject id and renews the token" do
        token = Api::SubjectSession.issue(subject_role)

        travel 10.minutes do
          get probe_path, headers: bearer(token)

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["id"]).to eq(subject_role.id)
          renewed = response.headers["Token"]
          expect(Api::SubjectSession.subject(renewed)).to eq(subject_role)
          expect(expiry_of(renewed)).to be > expiry_of(token)
        end
      end
    end
  end

  it "drops the subject id a client sends" do
    other = Role.create!(name: "other-#{SecureRandom.hex(3)}")

    get probe_path, params: {current_role_id: other.id}, headers: bearer(Api::SubjectSession.issue(subject_role))

    expect(response.parsed_body["id"]).to eq(subject_role.id)
  end

  it "answers 401 without a token, with an expired one or with a User's JWT, and renews nothing" do
    expired = Api::SubjectSession.issue(subject_role)
    user_jwt = JsonWebToken.encode(user_id: create(:user).id)

    [{}, bearer(user_jwt)].each do |headers|
      get probe_path, headers: headers
      expect(response).to have_http_status(:unauthorized)
      expect(response.headers["Token"]).to be_nil
    end
    travel(Api::SubjectSession.timeout + 1.minute) do
      get probe_path, headers: bearer(expired)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it "never authenticates a subject token as a User: 403 on what exists for Users, renewing nothing" do
    token = Api::SubjectSession.issue(subject_role)

    ["/api/v2/roles", "/api/v2/info/heartbeat", "/api/v2/roles/custom_action/user_only",
      "/api/v3/roles", "/api/v3/roles/custom_action/user_only"].each do |path|
      get path, headers: bearer(token)
      expect(response).to have_http_status(:forbidden), "expected 403 on #{path}"
      expect(response.headers["Token"]).to be_nil
      expect(response.headers["WWW-Authenticate"]).to be_nil
    end
  end

  # A valid subject session must not look expired to its client (model_driven_api#12): a path that
  # serves nothing answers 404, so a frontend can tell it from a session to renew.
  it "answers 404 to a valid subject session on a path that serves nothing" do
    token = Api::SubjectSession.issue(subject_role)

    ["/api/v2/roles/custom_action/no_such_action", "/api/v2/no_such_models/custom_action/whoami",
      "/api/v2/no_such_models", "/api/v3/roles/custom_action/no_such_action",
      "/api/v3/no_such_models/custom_action/whoami"].each do |path|
      get path, headers: bearer(token)
      expect(response).to have_http_status(:not_found), "expected 404 on #{path}"
      expect(response.headers["Token"]).to be_nil
    end
  end

  it "still answers 401 to an expired or forged subject token on a path that serves nothing" do
    token = Api::SubjectSession.issue(subject_role)

    travel(Api::SubjectSession.timeout + 1.minute) do
      get "/api/v2/roles/custom_action/no_such_action", headers: bearer(token)
      expect(response).to have_http_status(:unauthorized)
    end

    get "/api/v2/roles/custom_action/no_such_action", headers: bearer("forged")
    expect(response).to have_http_status(:unauthorized)
  end

  it "lets an endpoint set only the Token response header, never the client" do
    post login_path, params: {name: subject_role.name, response_headers: {"X-Forged" => "1"}}, as: :json

    expect(response).to have_http_status(:ok)
    expect(Api::SubjectSession.subject(response.headers["Token"])).to eq(subject_role)
    expect(response.headers["X-Other"]).to be_nil
    expect(response.headers["X-Forged"]).to be_nil

    post login_path, params: {name: "nobody", response_headers: {"Token" => "forged"}}, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.headers["Token"]).to be_nil
  end

  it "puts Access-Control-Allow-Headers on subject-facing answers, refusals included" do
    allow_headers = "Authorization, Content-Type"

    get probe_path
    expect(response).to have_http_status(:unauthorized)
    expect(response.headers["Access-Control-Allow-Headers"]).to eq(allow_headers)

    post login_path, params: {name: "nobody"}, as: :json
    expect(response.headers["Access-Control-Allow-Headers"]).to eq(allow_headers)

    get "/api/v2/roles/custom_action/user_only", headers: auth_headers_for(create(:user))
    expect(response.headers["Access-Control-Allow-Headers"]).to be_nil
  end

  describe "info/ntp" do
    it "answers a subject session and renews its token, on v2 and v3" do
      %w[v2 v3].each do |api_version|
        get "/api/#{api_version}/info/ntp", headers: bearer(Api::SubjectSession.issue(subject_role))

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["server_time_utc"]).to be_present
        expect(Api::SubjectSession.subject(response.headers["Token"])).to eq(subject_role)
      end
    end

    it "still answers Users, and refuses an expired subject token" do
      user = create(:user)
      get "/api/v2/info/ntp", headers: auth_headers_for(user)
      expect(response).to have_http_status(:ok)
      expect(JWT.decode(response.headers["Token"], nil, false).first["user_id"]).to eq(user.id)

      token = Api::SubjectSession.issue(subject_role)
      travel(Api::SubjectSession.timeout + 1.minute) do
        get "/api/v2/info/ntp", headers: bearer(token)
        expect(response).to have_http_status(:unauthorized)
      end
    end

    it "does not open the other info endpoints to a subject" do
      get "/api/v2/info/heartbeat", headers: bearer(Api::SubjectSession.issue(subject_role))
      expect(response).to have_http_status(:forbidden)
    end
  end

  it "keeps subject actions closed while subject sessions are not configured" do
    token = Api::SubjectSession.issue(subject_role)
    Api::SubjectSession.finder = nil

    get probe_path, headers: bearer(token)
    expect(response).to have_http_status(:unauthorized)
  end

  it "treats a custom action of a model without an Endpoints class as neither public nor subject-facing" do
    get "/api/v2/users/custom_action/whoami", headers: bearer(Api::SubjectSession.issue(subject_role))

    expect(response).to have_http_status(:not_found)
    expect(response.headers["Access-Control-Allow-Headers"]).to be_nil
  end
end
