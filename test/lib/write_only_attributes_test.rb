require "test_helper"

# A model's write_only_attributes (LdapServer#admin_password, thecore_auth_commons >= 3.8.0) are
# never among the attributes v3's JSON:API serializers read, whatever json_attrs says (private ticket 6084).
class Api::ResourceAttributeSetTest < ActiveSupport::TestCase
  test "MDA-123 leaves out the write-only attributes from the default and from an explicit only" do
    assert_includes Api::ResourceAttributeSet.for(LdapServer).attributes, :host
    refute_includes Api::ResourceAttributeSet.for(LdapServer).attributes, :admin_password
    assert_equal [:host], Api::ResourceAttributeSet.for(LdapServer, jattrs: {only: [:host, :admin_password]}).attributes
  end

  test "MDA-123 v3 serializes an LdapServer without its admin password" do
    server = LdapServer.create!(host: "ldap.example.com", base_dn: "dc=example,dc=com", admin_password: "Ldap-S3cret")
    json = Api::V3::SerializerFactory.serializer_for(LdapServer).new(server).serializable_hash.to_json

    assert_includes json, "ldap.example.com"
    refute_includes json, "Ldap-S3cret"
  end
end
