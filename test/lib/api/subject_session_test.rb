# frozen_string_literal: true

require 'test_helper'

module Api
  # Sessions for a non-User API subject (model_driven_api#11): a token signed with a key derived for
  # subject sessions alone, so it never opens a User's session and a User's JWT never opens a
  # subject's. The dummy app has no host models, so Role stands in for the subject.
  class SubjectSessionTest < ActiveSupport::TestCase
    include ActiveSupport::Testing::TimeHelpers

    setup do
      @previous_finder = Api::SubjectSession.finder
      Api::SubjectSession.finder = ->(id) { Role.find_by(id: id) }
      @role = Role.create!(name: "subject-#{SecureRandom.hex(3)}")
    end

    teardown { Api::SubjectSession.finder = @previous_finder }

    test 'issues a token whose subject is found again, with the id in sub' do
      token = Api::SubjectSession.issue(@role)

      assert_equal @role, Api::SubjectSession.subject(token)
      payload = JWT.decode(token, nil, false).first
      assert_equal @role.id, payload['sub']
      assert_not payload.key?('user_id')
    end

    test 'expires the token after SESSION_TIMEOUT_IN_MINUTES (31 by default)' do
      token = Api::SubjectSession.issue(@role)

      assert_in_delta 31.minutes.from_now.to_i, JWT.decode(token, nil, false).first['exp'], 5
      travel_to(32.minutes.from_now) { assert_nil Api::SubjectSession.subject(token) }
    end

    test "MDA-069 refuses a User's JWT, a blank or garbled token, and a subject no longer there" do
      user_jwt = JsonWebToken.encode(user_id: @role.id)

      assert_nil Api::SubjectSession.subject(user_jwt)
      assert_nil Api::SubjectSession.subject(nil)
      assert_nil Api::SubjectSession.subject('')
      assert_nil Api::SubjectSession.subject('not-a-jwt')

      token = Api::SubjectSession.issue(@role)
      @role.destroy!
      assert_nil Api::SubjectSession.subject(token)
    end

    test "MDA-069 is never accepted as a User's JWT" do
      assert_raises(JWT::VerificationError) { JsonWebToken.decode(Api::SubjectSession.issue(@role)) }
    end

    test 'finds no subject while no finder is configured' do
      token = Api::SubjectSession.issue(@role)
      Api::SubjectSession.finder = nil

      assert_equal false, Api::SubjectSession.enabled?
      assert_nil Api::SubjectSession.subject(token)
    end
  end
end
