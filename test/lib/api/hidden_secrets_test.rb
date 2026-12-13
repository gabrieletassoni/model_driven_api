require "test_helper"

# Api::HiddenSecrets: the secret-named columns of a model (private ticket 6313; default-deny by name since 3.25.0).
class Api::HiddenSecretsTest < ActiveSupport::TestCase
  # Subclassing a model runs thecore's default-module registry, which rewrites the json_attrs
  # class variable the subclass shares with its parent: put it back.
  setup { @saved_json_attrs = UsedToken.json_attrs }
  teardown { UsedToken.json_attrs = @saved_json_attrs }

  def token_hidden_by_json_attrs
    @token_hidden_by_json_attrs ||= Class.new(UsedToken) do
      def self.name = "UsedToken"
      def self.json_attrs = {except: [:token]}
    end
  end

  test "MDA-108 are the secrets Devise leaves out of the default JSON, not its sign-in tracking" do
    assert_equal ["encrypted_password"], Api::HiddenSecrets.for(User)
  end

  test "MDA-108 include write_only_attributes" do
    assert_includes Api::HiddenSecrets.for(LdapServer), "admin_password"
  end

  test "MDA-108 include a secret the model excepts in its own json_attrs" do
    assert_equal ["token"], Api::HiddenSecrets.for(token_hidden_by_json_attrs)
  end

  test "MDA-108 include every column named like a secret, unless the model declares it readable" do
    assert_equal ["token"], Api::HiddenSecrets.for(UsedToken)
    refute_includes UsedToken.ransackable_attributes, "token"

    readable = Class.new(UsedToken) do
      def self.name = "ReadableToken"
      def self.api_readable_secrets = %i[token]
    end
    assert_equal [], Api::HiddenSecrets.for(readable)
  end

  test "MDA-119 are not ransackable" do
    refute_includes User.ransackable_attributes, "encrypted_password"
    assert_includes User.ransackable_attributes, "email"
    assert_includes User.ransackable_attributes, "sign_in_count"
    refute_includes LdapServer.ransackable_attributes, "admin_password"
  end

  # thecore ADR 0014 kind A (docs/BEHAVIOUR_INVENTORY.md): this gem, which loads Ransack, owns the
  # rule. A model declaring only write_only_attributes, without thecore_auth_commons' own
  # LdapServer.ransackable_attributes override, still keeps its secret out of Ransack.
  test "MDA-119 keep write_only_attributes out of Ransack without the model's own override" do
    model = Class.new(ApplicationRecord) do
      self.table_name = "ldap_servers"
      def self.name = "WriteOnlyLdapServer"
      def self.write_only_attributes = %w[admin_password]
    end

    refute_includes model.ransackable_attributes, "admin_password"
    assert_includes model.ransackable_attributes, "host"
  end

  test "MDA-109 are refused to v2 request options too" do
    record = token_hidden_by_json_attrs.find(UsedToken.create!(user: create_user, token: "t-123").id)

    assert_equal({"id" => record.id}, record.as_json(Api::V2::RequestJsonAttrs.from_params(only: %w[id token])))
    # Since 3.25.0 a secret-named column is hidden even where the model doesn't hide it (MDA-116).
    assert_equal({}, UsedToken.find(record.id).as_json(Api::V2::RequestJsonAttrs.from_params(only: %w[token])))
  end
end
