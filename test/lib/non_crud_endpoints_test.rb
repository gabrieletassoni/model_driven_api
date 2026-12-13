# frozen_string_literal: true

require 'test_helper'

# The action registries of NonCrudEndpoints (public, subject and subject login actions), read by
# Api::V2::ApplicationController before it authenticates a custom action.
class NonCrudEndpointsRegistryTest < ActiveSupport::TestCase
  include G3Helpers

  setup do
    @unstub = stub_endpoint(:Probe, Class.new(NonCrudEndpoints))
    Endpoints::Probe.public_action :open
    Endpoints::Probe.subject_action :mine
    Endpoints::Probe.subject_login_action :sign_in
  end

  teardown do
    %i[open mine sign_in].each { |action| Endpoints::Probe.forget_subject_action action }
    @unstub.call
  end

  test 'MDA-072 registers public actions by endpoint model name' do
    assert_equal true, NonCrudEndpoints.public_action?('Probe', 'open')
    assert_equal false, NonCrudEndpoints.public_action?('Probe', :other)
    assert_equal false, NonCrudEndpoints.public_action?('Missing', 'open')
  end

  test 'MDA-072 makes subject and subject login actions public too' do
    assert_equal true, NonCrudEndpoints.public_action?('Probe', 'mine')
    assert_equal true, NonCrudEndpoints.public_action?('Probe', 'sign_in')
  end

  test 'MDA-072 tells subject actions from subject login actions' do
    assert_equal true, NonCrudEndpoints.subject_action?('Probe', 'mine')
    assert_equal false, NonCrudEndpoints.subject_action?('Probe', 'sign_in')
    assert_equal true, NonCrudEndpoints.subject_login_action?('Probe', 'sign_in')
    assert_equal false, NonCrudEndpoints.subject_login_action?('Probe', 'mine')
  end

  test 'MDA-072 counts both kinds as subject-facing, and nothing else' do
    assert_equal true, NonCrudEndpoints.subject_facing_action?('Probe', 'mine')
    assert_equal true, NonCrudEndpoints.subject_facing_action?('Probe', 'sign_in')
    assert_equal false, NonCrudEndpoints.subject_facing_action?('Probe', 'open')
  end

  test 'MDA-072 forgets every registration of an action' do
    Endpoints::Probe.forget_subject_action :mine

    assert_equal false, NonCrudEndpoints.subject_action?('Probe', 'mine')
    assert_equal false, NonCrudEndpoints.public_action?('Probe', 'mine')
  end

  test 'MDA-072 keeps the registration helpers private' do
    assert_raises(NoMethodError) { NonCrudEndpoints.register({}, :x) }
    assert_raises(NoMethodError) { NonCrudEndpoints.registered?({}, 'Probe', :x) }
  end
end
