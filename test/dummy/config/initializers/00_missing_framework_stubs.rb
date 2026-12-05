# Stub the action_mailbox config accessor so third-party engine initializers
# (e.g. thecore_background_jobs) don't blow up: Action Mailbox is not loaded in this api_only
# dummy app. Active Storage is (rails/all), and a stub here would replace the service set in
# environments/test.rb, which thecore_backend_commons' has_many_attached needs at boot.
module MissingFrameworkStubs
  def action_mailbox
    @action_mailbox ||= ActiveSupport::OrderedOptions.new.tap do |o|
      o.queues = ActiveSupport::OrderedOptions.new
    end
  end
end

Rails::Application::Configuration.prepend MissingFrameworkStubs
