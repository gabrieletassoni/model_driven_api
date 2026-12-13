# frozen_string_literal: true

require 'test_helper'

# The API answers in the language the client asks for (Accept-Language, HttpAcceptLanguage::AutoLocale
# in Api::V2::ApplicationController). The library is this gem's own dependency (model_driven_api#14):
# thecore_backend_commons stops bringing it (its BC-079).
module Api
  module V2
    class AcceptLanguageTest < ActionDispatch::IntegrationTest
      setup do
        @headers = auth_headers_for(create_user)
        @role = create_role
      end

      # A validation error translated through I18n (errors.messages.blank), the way a model's own
      # validations reach the client.
      def with_destroy_blocked
        Role.define_method(:destroy) do
          errors.add(:base, :blank)
          false
        end
        yield
      ensure
        Role.send(:remove_method, :destroy)
      end

      test 'a request with Accept-Language: it is answered in Italian' do
        with_destroy_blocked { delete "/api/v2/roles/#{@role.id}", headers: @headers.merge('Accept-Language' => 'it') }

        assert_response :unprocessable_entity
        assert_includes JSON.parse(response.body)['error'], 'non può essere lasciato in bianco'
      end

      test 'a request with Accept-Language: en is answered in English' do
        with_destroy_blocked { delete "/api/v2/roles/#{@role.id}", headers: @headers.merge('Accept-Language' => 'en') }

        assert_includes JSON.parse(response.body)['error'], "can't be blank"
      end
    end
  end
end
