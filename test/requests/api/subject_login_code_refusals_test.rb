# frozen_string_literal: true

require 'test_helper'

# What opens no session although a sign-in was accepted (ADR 0008): the app reads one refusal, whatever is wrong.
class SubjectLoginCodeRefusalsTest < ActionDispatch::IntegrationTest
  include LoginCodeProbe

  test 'MDA-151 a wrong verifier opens nothing and spends the code' do
    with_subject_oauth do
      [nil, '', CHALLENGE, "#{VERIFIER}=", { 'a' => VERIFIER }].each do |wrong|
        code = accepted_code

        exchange code, wrong
        assert_refused

        exchange code, VERIFIER
        assert_refused
      end
    end
  end

  test 'MDA-151 a code nobody was given opens nothing' do
    with_subject_oauth do
      accepted_code

      [nil, '', 'made-up', ['made-up'], { 'a' => 'b' }].each do |code|
        exchange code, VERIFIER
        assert_refused
      end
    end
  end

  test 'MDA-151 a subject gone in the meantime opens nothing' do
    with_subject_oauth do
      code = accepted_code
      @subject_role.destroy!

      exchange code, VERIFIER
      assert_refused
    end
  end

  test 'MDA-151 no code without the challenge of the browser that started, which serves one sign-in only' do
    with_subject_oauth do
      accepted_code
      @started_with = nil

      logged = capture_errors { return_from 'google', email: 'known@example.com' }
      assert_returned_to_app 'provider_error'
      assert_match(/no challenge/, logged.join)
      assert_no_match(/known@example.com/, logged.join)
    end
  end
end
