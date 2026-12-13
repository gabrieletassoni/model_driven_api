require "test_helper"

# GET /api/v2|v3/info/settings returns every setting except the value of a Secret setting, which
# is write-only (host ADR 0046 point 10, private ticket 6084): the key stays, its value is null.
class ApiInfoSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    ThecoreSettings::Setting.create!(ns: "smtp", key: "password", raw: "Smtp-S3cret")
    ThecoreSettings::Setting.create!(ns: "smtp", key: "user_name", raw: "mailer")
    ThecoreSettings::Setting.create!(ns: "vapid", key: "private_key", raw: "PRIVATE-PEM")
    ThecoreSettings::Setting.create!(ns: "vapid", key: "public_key", raw: "PUBLIC-PEM")
  end

  %w[v2 v3].each do |version|
    test "MDA-104 #{version} keeps the secret keys with a null value and the other values as they are" do
      get "/api/#{version}/info/settings", headers: auth_headers_for(@user)

      assert_response 200
      refute_includes response.body, "Smtp-S3cret"
      refute_includes response.body, "PRIVATE-PEM"
      body = JSON.parse(response.body)
      assert_equal({"password" => nil, "user_name" => "mailer"}, body["smtp"])
      assert_equal({"private_key" => nil, "public_key" => "PUBLIC-PEM"}, body["vapid"])
    end
  end
end
