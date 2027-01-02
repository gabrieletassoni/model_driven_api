# frozen_string_literal: true

# One rule wherever v2 and v3 write a User (MDA-044, MDA-045, MDA-055, MDA-168; #18), by the model and the
# record, not by how the path spells them: on their own record a
# user can't change admin, locked or their roles, can't write a hidden secret column (the password
# changes only through password/password_confirmation, which Devise hashes), and can't delete
# themselves: 403. A body without the attributes is no error. Other users' records are left to the
# abilities. The including controller defines self_update_attributes.
module ApiUserSelfGuard
  extend ActiveSupport::Concern

  PRIVILEGE_KEYS = %w[admin locked role_ids roles].freeze

  included do
    before_action :guard_self_update, only: %i[update patch update_multi], if: :own_record?
    before_action :guard_self_destroy, only: %i[destroy destroy_multi], if: :own_record?
  end

  private

  # Whether the request writes the caller's own User record, one of several in a multi action. A custom
  # action's route is none of the CRUD: the action authorizes itself.
  def own_record?
    return false if current_user.blank? || @model != User || custom_action?
    return @record == current_user if @record

    ids = Array(params[:ids]).flat_map { |value| value.to_s.split(',') }
    User.where(id: ids).exists?(id: current_user.id)
  end

  def guard_self_update
    attrs = self_update_attributes
    return unless attrs.is_a?(Hash)
    if attrs.keys.intersect?(PRIVILEGE_KEYS)
      return unauthorized!(CanCan::AccessDenied.new('You cannot demote yourself'))
    end

    secret = (attrs.keys & Api::HiddenSecrets.for(User)).first
    return unless secret

    unauthorized!(CanCan::AccessDenied.new("You cannot change #{secret}: use password and password_confirmation"))
  end

  def guard_self_destroy
    unauthorized!(CanCan::AccessDenied.new('You cannot delete yourself'))
  end
end
