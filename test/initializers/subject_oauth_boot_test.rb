# frozen_string_literal: true

require 'test_helper'
require 'open3'

# The subjects' OAuth sign-in is set up from the environment at boot, so each case boots the Dummy app
# in its own process and reads RESULT_* markers (never the last line: SimpleCov prints at exit).
class SubjectOauthBootTest < ActiveSupport::TestCase
  PROBE = <<~'RUBY'
    ENV.delete('REDIS_URL')
    require File.expand_path('test/dummy/config/environment', Dir.pwd)
    route, start = %w[/auth/subject/google/callback /api/v2/auth/subject/google].map do |path|
      Rails.application.routes.recognize_path(path).values_at(:controller, :action).join('#')
    rescue ActionController::RoutingError
      'none'
    end
    strategy = OmniAuth::Strategies::GoogleOauth2.new(nil, name: 'google', path_prefix: '/auth/subject')
    env = Rack::MockRequest.env_for('/auth/subject/google/callback').merge('omniauth.error.strategy' => strategy,
                                                                          'omniauth.error.type' => :access_denied)
    puts "RESULT_STACKS=#{Rails.application.middleware.count { |m| m.klass == OmniAuth::Builder }}"
    puts "RESULT_ROUTE=#{route}"
    puts "RESULT_START=#{start.start_with?('api/v2/auth/') ? start : 'none'}"
    puts "RESULT_FAILURE=#{OmniAuth.config.on_failure.call(env)[1]['location'] rescue 'none'}"
  RUBY

  test 'MDA-149 with the return URL: a stack of its own next to the Users, the callback and the failures' do
    result = boot('SUBJECT_OAUTH_RETURN_URL' => 'https://app.example.com/#/')

    assert_equal '2', result['STACKS']
    assert_equal 'api/v2/auth/subject_oauth#callback', result['ROUTE']
    assert_equal 'api/v2/auth/subject_oauth#start', result['START']
    assert_equal 'https://app.example.com/#/?error=cancelled', result['FAILURE']
  end

  test 'MDA-149 without it nothing is added' do
    assert_equal({ 'STACKS' => '1', 'ROUTE' => 'none', 'START' => 'none', 'FAILURE' => 'none' }, boot({}))
  end

  private

  def boot(env)
    variables = { 'SUBJECT_OAUTH_RETURN_URL' => nil, 'GOOGLE_CLIENT_ID' => 'gid', 'GOOGLE_CLIENT_SECRET' => 'gsecret',
                  'RAILS_ENV' => 'test' }
    output, status = Open3.capture2e(variables.merge(env), RbConfig.ruby, '-e', PROBE,
                                     chdir: ModelDrivenApi::Engine.root.to_s)
    assert status.success?, output
    output.lines.grep(/\ARESULT_/).to_h { |line| line.chomp.delete_prefix('RESULT_').split('=', 2) }
  end
end
