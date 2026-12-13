class Api::V3::UsersController < Api::V3::ApplicationController
  include ::ApiUserSelfGuard

  private

  def self_update_attributes
    params.dig("data", "attributes")
  end
end
