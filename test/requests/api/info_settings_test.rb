require "test_helper"

# GET /api/v2|v3/info/settings: an admin gets every setting, a Secret setting's value null (write-only,
# host ADR 0046 point 10, private ticket 6084); a non-admin gets no namespace holding a Secret key (#40).
class ApiInfoSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @admin = create_user(admin: true)
    ThecoreSettings::Setting.create!(ns: "smtp", key: "password", raw: "Smtp-S3cret")
    ThecoreSettings::Setting.create!(ns: "smtp", key: "user_name", raw: "mailer")
    ThecoreSettings::Setting.create!(ns: "vapid", key: "private_key", raw: "PRIVATE-PEM")
    ThecoreSettings::Setting.create!(ns: "vapid", key: "public_key", raw: "PUBLIC-PEM")
    ThecoreSettings::Setting.create!(ns: "track", key: "enable_receipt", raw: "1")
    ThecoreSettings::Setting.create!(ns: "schedules", key: "long_term_stocks_days", raw: "30")
    ThecoreSettings::Setting.create!(ns: "main", key: "app_name", raw: "MyShop")
  end

  %w[v2 v3].each do |version|
    test "MDA-104 #{version} an admin gets every namespace, the secret keys with a null value" do
      get "/api/#{version}/info/settings", headers: auth_headers_for(@admin)

      assert_response 200
      refute_includes response.body, "Smtp-S3cret"
      refute_includes response.body, "PRIVATE-PEM"
      body = JSON.parse(response.body)
      assert_equal({"password" => nil, "user_name" => "mailer"}, body["smtp"])
      assert_equal({"private_key" => nil, "public_key" => "PUBLIC-PEM"}, body["vapid"])
      assert_equal({"enable_receipt" => "1"}, body["track"])
    end

    test "MDA-140 #{version} a non-admin gets no namespace holding a Secret key" do
      get "/api/#{version}/info/settings", headers: auth_headers_for(@user)

      assert_response 200
      assert_equal({"track" => {"enable_receipt" => "1"}, "schedules" => {"long_term_stocks_days" => "30"},
                    "main" => {"app_name" => "MyShop"}}, JSON.parse(response.body))
    end
  end
end
