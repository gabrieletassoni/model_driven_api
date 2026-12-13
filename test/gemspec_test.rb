# frozen_string_literal: true

require 'active_support'
require 'active_support/test_case'
require 'minitest/autorun'
require 'rubygems'

# What the published gem declares, read from the gemspec as `gem build` does (no Rails boot).
class GemspecTest < ActiveSupport::TestCase
  SPEC = Dir.chdir(File.expand_path('..', __dir__)) { Gem::Specification.load('model_driven_api.gemspec') }

  # The ATOM CI line's Rails line (thecore ADR 0012).
  def test_rails_8_1_only
    rails = SPEC.runtime_dependencies.find { |d| d.name == 'rails' }
    assert rails, 'rails is a runtime dependency'
    assert rails.requirement.satisfied_by?(Gem::Version.new('8.1.0'))
    assert_not rails.requirement.satisfied_by?(Gem::Version.new('8.0.4'))
    assert_not rails.requirement.satisfied_by?(Gem::Version.new('8.2.0'))
  end

  # The MIT licence, shipped with the gem and naming its copyright holder.
  def test_mit_licence_with_its_file_and_holder
    assert_equal ['MIT'], SPEC.licenses
    assert_includes SPEC.files, 'MIT-LICENSE'
    assert_match(/Copyright \d{4}(-\d{4})? Gabriele Tassoni/, File.read(File.expand_path('../MIT-LICENSE', __dir__)))
  end

  # The WebSocket JWT decoder this gem registers exists from thecore_backend_commons 3.17.0 on
  # (thecore ADR 0014 kind B, released as a pair).
  def test_requires_the_backend_commons_with_the_jwt_decoder_extension_point
    commons = SPEC.runtime_dependencies.find { |d| d.name == 'thecore_backend_commons' }
    assert_not commons.requirement.satisfied_by?(Gem::Version.new('3.16.0'))
    assert commons.requirement.satisfied_by?(Gem::Version.new('3.17.0'))
  end

  # Api::V2::ApplicationController includes HttpAcceptLanguage::AutoLocale: the gem is declared here,
  # not left to thecore_backend_commons, which stops bringing it (model_driven_api#14, its BC-079).
  def test_declares_http_accept_language
    accept_language = SPEC.runtime_dependencies.find { |d| d.name == 'http_accept_language' }
    assert accept_language, 'http_accept_language is a runtime dependency'
    assert accept_language.requirement.satisfied_by?(Gem::Version.new('2.1.1'))
  end
end
