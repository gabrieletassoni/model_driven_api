# frozen_string_literal: true

require 'test_helper'
require 'open3'

# The Session mode is read at boot (docs/BEHAVIOUR_INVENTORY.md, MDA-161, MDA-162; ADR 0009, #57): what the
# boot refuses, and CORS, which is built with the middleware stack. The boots are child processes that
# print RESULT_* markers (never the last line: SimpleCov prints at exit).
class SessionModeBootTest < ActionDispatch::IntegrationTest
  FRONTEND = 'https://app.example.com'
  PROBE = <<~'RUBY'
    ENV.delete('REDIS_URL')
    require File.expand_path('test/dummy/config/environment', Dir.pwd)
    app = Rack::MockRequest.new(Rails.application)
    show = lambda do |name, answer|
      puts "RESULT_#{name}=#{answer.headers.values_at('access-control-allow-origin', 'access-control-allow-credentials').inspect}"
    end
    %w[https://app.example.com https://other.example.com].each_with_index do |origin, index|
      asked = { 'HTTP_ORIGIN' => origin, 'HTTP_ACCESS_CONTROL_REQUEST_METHOD' => 'POST',
                'HTTP_ACCESS_CONTROL_REQUEST_HEADERS' => 'content-type,x-thecore-csrf' }
      show.call("PREFLIGHT#{index}", app.request('OPTIONS', '/api/v2/roles', asked))
      show.call("ANSWER#{index}", app.get('/api/v2/info/version', 'HTTP_ORIGIN' => origin))
    end
  RUBY

  def enforce(mode, origins)
    with_env('THECORE_SESSION_MODE' => mode, 'CORS_ORIGINS' => origins) { Api::BrowserSession.enforce_configuration! }
  end

  def boot(env)
    Open3.capture2e({ 'RAILS_ENV' => 'test' }.merge(env), RbConfig.ruby, '-e', PROBE,
                    chdir: ModelDrivenApi::Engine.root.to_s)
  end

  test 'MDA-161 the boot fails on an unknown session mode, naming the variable' do
    %w[Cookie cookies token].each do |mode|
      error = assert_raises(ArgumentError, mode) { enforce(mode, FRONTEND) }
      assert_includes error.message, 'THECORE_SESSION_MODE'
      assert_includes error.message, mode
    end
  end

  test 'MDA-161 cookie mode needs exact origins: none, blank or a wildcard fails' do
    [nil, '', ' , ', '*', "#{FRONTEND}, *", 'https://*.example.com'].each do |origins|
      error = assert_raises(ArgumentError, origins.inspect) { enforce('cookie', origins) }
      assert_includes error.message, 'CORS_ORIGINS'
    end
    assert_nothing_raised { enforce('cookie', "#{FRONTEND}, https://else.example.com") }
  end

  test 'MDA-161 legacy mode boots with any CORS_ORIGINS' do
    [nil, '', 'legacy'].product([nil, '', '*', FRONTEND]).each do |mode, origins|
      assert_nothing_raised { enforce(mode, origins) }
    end
  end

  test 'MDA-161 the application itself does not boot with a configuration that is refused' do
    output, status = boot('THECORE_SESSION_MODE' => 'cookie', 'CORS_ORIGINS' => nil)

    assert_not status.success?
    assert_includes output, 'CORS_ORIGINS'
    assert_not_includes output, 'RESULT_'
  end

  test 'MDA-162 CORS in cookie mode: credentials and the CSRF header, for listed origins only' do
    output, status = boot('THECORE_SESSION_MODE' => 'cookie', 'CORS_ORIGINS' => FRONTEND)

    assert status.success?, output
    allowed = [FRONTEND, 'true'].inspect
    refused = [nil, nil].inspect
    results = output.lines.grep(/\ARESULT_/).to_h { |line| line.chomp.delete_prefix('RESULT_').split('=', 2) }
    assert_equal({ 'PREFLIGHT0' => allowed, 'ANSWER0' => allowed, 'PREFLIGHT1' => refused, 'ANSWER1' => refused },
                 results)
  end

  test 'MDA-162 CORS in legacy mode: no credentials and no CSRF header, as before' do
    get '/api/v2/info/version', headers: { 'Origin' => FRONTEND }
    assert_equal FRONTEND, response.headers['Access-Control-Allow-Origin']
    assert_nil response.headers['Access-Control-Allow-Credentials']

    process :options, '/api/v2/roles', headers: { 'Origin' => FRONTEND, 'Access-Control-Request-Method' => 'POST',
                                                  'Access-Control-Request-Headers' => 'x-thecore-csrf' }
    assert_nil response.headers['Access-Control-Allow-Origin']
  end
end
