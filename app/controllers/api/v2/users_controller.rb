class Api::V2::UsersController < Api::V2::ApplicationController
  include ::ApiUserSelfGuard

  private

  def self_update_attributes
    params[:user].presence || params[:users]
  end
end
