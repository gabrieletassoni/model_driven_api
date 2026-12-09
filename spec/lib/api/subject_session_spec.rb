require "rails_helper"

# Sessions for a non-User API subject (model_driven_api#11): a token signed with a key derived for
# subject sessions alone, so it never opens a User's session and a User's JWT never opens a
# subject's. The dummy app has no host models, so Role stands in for the subject.
RSpec.describe Api::SubjectSession do
  include ActiveSupport::Testing::TimeHelpers

  let(:role) { Role.create!(name: "subject-#{SecureRandom.hex(3)}") }

  around do |example|
    previous = described_class.finder
    described_class.finder = ->(id) { Role.find_by(id: id) }
    example.run
  ensure
    described_class.finder = previous
  end

  it "issues a token whose subject is found again, with the id in sub" do
    token = described_class.issue(role)

    expect(described_class.subject(token)).to eq(role)
    payload = JWT.decode(token, nil, false).first
    expect(payload["sub"]).to eq(role.id)
    expect(payload).not_to have_key("user_id")
  end

  it "expires the token after SESSION_TIMEOUT_IN_MINUTES (31 by default)" do
    token = described_class.issue(role)

    expect(JWT.decode(token, nil, false).first["exp"]).to be_within(5).of(31.minutes.from_now.to_i)
    travel_to(32.minutes.from_now) { expect(described_class.subject(token)).to be_nil }
  end

  it "refuses a User's JWT, a blank or garbled token, and a subject no longer there" do
    user_jwt = JsonWebToken.encode(user_id: role.id)

    expect(described_class.subject(user_jwt)).to be_nil
    expect(described_class.subject(nil)).to be_nil
    expect(described_class.subject("")).to be_nil
    expect(described_class.subject("not-a-jwt")).to be_nil

    token = described_class.issue(role)
    role.destroy!
    expect(described_class.subject(token)).to be_nil
  end

  it "is never accepted as a User's JWT" do
    expect { JsonWebToken.decode(described_class.issue(role)) }.to raise_error(JWT::VerificationError)
  end

  it "finds no subject while no finder is configured" do
    token = described_class.issue(role)
    described_class.finder = nil

    expect(described_class.enabled?).to be(false)
    expect(described_class.subject(token)).to be_nil
  end
end
