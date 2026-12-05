require "rails_helper"

# Abilities with conditions (`can :manage, Thing, user_id: user.id` in mysensor, `can :read, Todo,
# todo_assignees: { user_id: user.id }` in myapp) must hold on the records themselves. CanCanCan
# ignores conditions when it authorizes a class, so every action that reads or writes records has
# to check the records (show, update_multi, destroy_multi) or scope the query (index). Abilities
# without conditions, such as the Role/Permission/Predicate ones and admins' `can :manage, :all`,
# match every record, so they see exactly what they saw before.
RSpec.describe "Record-level authorization on the CRUD API", type: :request do
  let(:user) { create(:user) }
  let(:other) { create(:user) }
  let(:headers) { auth_headers_for(user) }
  let!(:mine) { create(:push_subscriber, user: user) }
  let!(:theirs) { create(:push_subscriber, user: other) }
  let!(:my_role) { create(:role).tap { |r| RoleUser.create!(role: r, user: user) } }
  let!(:shared_role) { create(:role).tap { |r| [user, other].each { |u| RoleUser.create!(role: r, user: u) } } }
  let!(:their_role) { create(:role).tap { |r| RoleUser.create!(role: r, user: other) } }

  around do |example|
    original_initialize = Ability.instance_method(:initialize)
    Ability.define_method(:initialize) do |u|
      return unless u
      can :manage, PushSubscriber, user_id: u.id # mysensor's shape
      can :read, Role, role_users: {user_id: u.id} # myapp's Todo shape: condition through an association
    end
    example.run
  ensure
    Ability.define_method(:initialize, original_initialize)
  end

  # ApiExceptionManagement maps AccessDenied to 403 in production only; here the exception itself
  # is the observable outcome.
  def without_exception_rendering
    allow(Rails.application).to receive(:env_config)
      .and_return(Rails.application.env_config.merge("action_dispatch.show_exceptions" => :none))
  end

  def ids(body)
    JSON.parse(body).map { |r| r["id"] }
  end

  describe "v2 show" do
    it "returns a record the conditions allow" do
      get "/api/v2/push_subscribers/#{mine.id}", headers: headers
      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)["id"]).to eq(mine.id)
    end

    it "refuses a record the conditions do not allow" do
      without_exception_rendering
      expect { get "/api/v2/push_subscribers/#{theirs.id}", headers: headers }.to raise_error(CanCan::AccessDenied)
    end

    it "refuses a record outside a condition through an association" do
      without_exception_rendering
      expect { get "/api/v2/roles/#{their_role.id}", headers: headers }.to raise_error(CanCan::AccessDenied)
    end
  end

  describe "v2 index" do
    it "lists only the records the conditions allow" do
      get "/api/v2/push_subscribers", headers: headers
      expect(response).to have_http_status(:ok)
      expect(ids(response.body)).to eq([mine.id])
    end

    it "lists each record once through an association condition, with its total" do
      get "/api/v2/roles", params: {page: 1, per: 10}, headers: headers
      expect(ids(response.body)).to contain_exactly(my_role.id, shared_role.id)
      expect(response.headers["Content-Range"]).to end_with("/2")
    end

    it "still applies the Ransack query on top" do
      get "/api/v2/roles", params: {q: {id_eq: shared_role.id}}, headers: headers
      expect(ids(response.body)).to eq([shared_role.id])
    end

    it "answers the empty-collection 404 when nothing is allowed" do
      get "/api/v2/roles", params: {q: {id_eq: their_role.id}}, headers: headers
      expect(response).to have_http_status(:not_found)
      expect(JSON.parse(response.body)).to eq([])
    end
  end

  describe "v2 update_multi and destroy_multi" do
    it "refuses, changing nothing, when one of the records is not allowed" do
      without_exception_rendering
      expect {
        put "/api/v2/push_subscribers/#{mine.id}/multi",
          params: {ids: "#{mine.id},#{theirs.id}", push_subscriber: {user_agent: "changed"}}.to_json, headers: headers.merge("Content-Type" => "application/json")
      }.to raise_error(CanCan::AccessDenied)
      expect([mine.reload.user_agent, theirs.reload.user_agent]).to all(eq("Mozilla/5.0 TestBrowser"))
    end

    it "updates the records when all of them are allowed" do
      put "/api/v2/push_subscribers/#{mine.id}/multi",
        params: {ids: mine.id.to_s, push_subscriber: {user_agent: "changed"}}.to_json, headers: headers.merge("Content-Type" => "application/json")
      expect(response).to have_http_status(:ok)
      expect(mine.reload.user_agent).to eq("changed")
    end

    it "refuses, destroying nothing, when one of the records is not allowed" do
      without_exception_rendering
      expect {
        delete "/api/v2/push_subscribers/#{mine.id}/multi?ids=#{mine.id},#{theirs.id}", headers: headers
      }.to raise_error(CanCan::AccessDenied)
      expect(PushSubscriber.where(id: [mine.id, theirs.id]).count).to eq(2)
    end
  end

  describe "v3 index" do
    it "lists only the records the conditions allow" do
      get "/api/v3/push_subscribers", headers: headers
      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)["data"].map { |r| r["id"].to_i }).to eq([mine.id])
      expect(JSON.parse(response.body).dig("meta", "total")).to eq(1)
    end
  end

  context "with an ability without conditions" do
    around do |example|
      scoped = Ability.instance_method(:initialize)
      Ability.define_method(:initialize) { |u| can(:manage, :all) if u }
      example.run
    ensure
      Ability.define_method(:initialize, scoped)
    end

    it "keeps listing and reading every record" do
      get "/api/v2/push_subscribers", headers: headers
      expect(ids(response.body)).to contain_exactly(mine.id, theirs.id)
      get "/api/v2/push_subscribers/#{theirs.id}", headers: headers
      expect(response).to have_http_status(:ok)
    end
  end
end
