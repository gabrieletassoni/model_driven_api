require "test_helper"

# The OAuth routes exist only when a provider is configured (ThecoreAuthCommons.oauth_vars?), so
# the routes are redrawn here as on such an installation. POST /api/v2|v3/auth/jwt (the frontend
# token exchange) is gone (private ticket 5860): no frontend used it. The OmniAuth callback stays.
class ApiOauthRoutesTest < ActionDispatch::IntegrationTest
  # Runs the block with the routes drawn as with a provider configured.
  def with_oauth_provider
    ThecoreAuthCommons.stub(:oauth_vars?, true) do
      Rails.application.reload_routes!
      yield
    end
  end

  teardown { Rails.application.reload_routes! }

  def route_for(method, path)
    Rails.application.routes.recognize_path(path, method: method)
  rescue ActionController::RoutingError
    nil
  end

  %w[v2 v3].each do |version|
    test "MDA-023 has no token exchange at POST /api/#{version}/auth/jwt: 404" do
      with_oauth_provider do
        route = route_for(:post, "/api/#{version}/auth/jwt")
        refute route && route[:action] == "exchange_token", "expected no exchange_token route, got #{route.inspect}"
        refute_includes Api::V2::Auth::OauthController.action_methods, "exchange_token"

        post "/api/#{version}/auth/jwt", params: {provider: "google", provider_token: "x"}.to_json,
          headers: auth_headers_for(create_user).merge("Content-Type" => "application/json")
        assert_response 404
      end
    end
  end

  test "keeps the OmniAuth callback" do
    with_oauth_provider do
      assert_equal({controller: "api/v2/auth/oauth", action: "callback"}, route_for(:get, "/auth/google/callback")&.slice(:controller, :action))
      assert_equal({controller: "api/v2/auth/oauth", action: "callback"}, route_for(:get, "/api/v2/auth/google/callback")&.slice(:controller, :action))
    end
  end
end
