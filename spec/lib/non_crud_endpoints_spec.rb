require "rails_helper"

# The action registries of NonCrudEndpoints (public, subject and subject login actions), read by
# Api::V2::ApplicationController before it authenticates a custom action.
RSpec.describe NonCrudEndpoints do
  before do
    stub_const("Endpoints::Probe", Class.new(described_class))
    Endpoints::Probe.public_action :open
    Endpoints::Probe.subject_action :mine
    Endpoints::Probe.subject_login_action :sign_in
  end

  after do
    %i[open mine sign_in].each { |action| Endpoints::Probe.forget_subject_action action }
  end

  it "registers public actions by endpoint model name" do
    expect(described_class.public_action?("Probe", "open")).to be(true)
    expect(described_class.public_action?("Probe", :other)).to be(false)
    expect(described_class.public_action?("Missing", "open")).to be(false)
  end

  it "makes subject and subject login actions public too" do
    expect(described_class.public_action?("Probe", "mine")).to be(true)
    expect(described_class.public_action?("Probe", "sign_in")).to be(true)
  end

  it "tells subject actions from subject login actions" do
    expect(described_class.subject_action?("Probe", "mine")).to be(true)
    expect(described_class.subject_action?("Probe", "sign_in")).to be(false)
    expect(described_class.subject_login_action?("Probe", "sign_in")).to be(true)
    expect(described_class.subject_login_action?("Probe", "mine")).to be(false)
  end

  it "counts both kinds as subject-facing, and nothing else" do
    expect(described_class.subject_facing_action?("Probe", "mine")).to be(true)
    expect(described_class.subject_facing_action?("Probe", "sign_in")).to be(true)
    expect(described_class.subject_facing_action?("Probe", "open")).to be(false)
  end

  it "forgets every registration of an action" do
    Endpoints::Probe.forget_subject_action :mine

    expect(described_class.subject_action?("Probe", "mine")).to be(false)
    expect(described_class.public_action?("Probe", "mine")).to be(false)
  end

  it "keeps the registration helpers private" do
    expect { described_class.register({}, :x) }.to raise_error(NoMethodError)
    expect { described_class.registered?({}, "Probe", :x) }.to raise_error(NoMethodError)
  end
end
