# frozen_string_literal: true

require 'test_helper'
require 'open3'

# MDA-143: the concerns this gem includes into reloadable classes are still there after a development
# code reload (#42). Test and production never reload, so a child process boots the Dummy app in
# development.
class ConcernsReloadTest < ActiveSupport::TestCase
  CLEAN_ENV = { 'RAILS_ENV' => 'development', 'JUNIT_REPORT_DIR' => nil, 'RUBYOPT' => nil }.freeze

  CONCERNS = {
    'ApplicationRecord' => 'ModelDrivenApiApplicationRecord',
    'User' => 'ModelDrivenApiUser',
    'Role' => 'ModelDrivenApiRole',
    'PushSubscriber' => 'ModelDrivenApiPushSubscriber',
    'PushMessage' => 'ModelDrivenApiPushMessage'
  }.freeze

  PROBE = <<~RUBY.freeze
    concerns = #{CONCERNS.inspect}
    snapshot = lambda do
      concerns.to_h { |klass, concern| [klass, klass.constantize.include?(concern.constantize)] }.merge(
        'json_attrs' => %w[User Role PushSubscriber PushMessage].to_h { |name| [name, name.constantize.json_attrs] }
      )
    end
    classes = concerns.keys.to_h { |name| [name, name.constantize] }
    before = snapshot.call
    Rails.application.reloader.reload!
    reloaded = classes.reject { |name, klass| name.constantize.equal?(klass) }.keys
    print JSON.generate(before: before, after: snapshot.call, reloaded: reloaded)
  RUBY

  test 'MDA-143 the model concerns and their json_attrs are back after a code reload' do
    dummy = File.expand_path('../dummy', __dir__)
    output, status = Open3.capture2e(CLEAN_ENV, 'bin/rails', 'runner', PROBE, chdir: dummy)
    assert status.success?, output
    result = JSON.parse(output.lines.last.to_s)

    assert_equal CONCERNS.keys, result['reloaded'], 'the reload must rebuild every class'
    CONCERNS.each_key { |klass| assert result['before'][klass], "#{klass} has its concern at boot" }
    assert_equal result['before'], result['after']
    assert_equal %w[p256dh auth], result['after']['json_attrs']['PushSubscriber']['except']
  end
end
