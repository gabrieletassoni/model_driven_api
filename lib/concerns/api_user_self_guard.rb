# One rule for the v2 and v3 users endpoints (MDA-044, MDA-045, MDA-055; #18): on their own record a
# user can't change admin, locked or their roles, can't write a hidden secret column (the password
# changes only through password/password_confirmation, which Devise hashes), and can't delete
# themselves: 403. A body without the attributes is no error. Other users' records are left to the
# abilities. The including controller defines self_update_attributes.
module ApiUserSelfGuard
  extend ActiveSupport::Concern

  PRIVILEGE_KEYS = %w[admin locked role_ids roles].freeze

  included do
    before_action :guard_self_update, only: %i[update patch]
    before_action :guard_self_destroy, only: :destroy
  end

  private

  def own_record?
    current_user.present? && params[:id].to_s == current_user.id.to_s
  end

  def guard_self_update
    return unless own_record?

    attrs = self_update_attributes
    return unless attrs.is_a?(Hash)
    return unauthorized!(CanCan::AccessDenied.new("You cannot demote yourself")) if attrs.keys.intersect?(PRIVILEGE_KEYS)

    secret = (attrs.keys & Api::HiddenSecrets.for(User)).first
    unauthorized!(CanCan::AccessDenied.new("You cannot change #{secret}: use password and password_confirmation")) if secret
  end

  def guard_self_destroy
    unauthorized!(CanCan::AccessDenied.new("You cannot delete yourself")) if own_record?
  end
end
