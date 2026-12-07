# Minimal records for the tests (they replace the old FactoryBot factories): each builder takes the
# attributes a test cares about and fills the rest with valid defaults.
module TestRecords
  PASSWORD = "password123".freeze

  def self.next_seq = (@seq = (@seq || 0) + 1)

  def create_user(**attrs)
    User.create!({email: "user#{TestRecords.next_seq}@example.com", encrypted_password: BCrypt::Password.create(PASSWORD)}.merge(attrs))
  end

  def create_role(**attrs)
    Role.create!({name: "Role #{TestRecords.next_seq}"}.merge(attrs))
  end

  def create_push_subscriber(**attrs)
    PushSubscriber.create!({
      user: attrs.key?(:user) ? attrs.delete(:user) : create_user,
      endpoint: "https://push.example.com/subscriber-#{TestRecords.next_seq}",
      p256dh: "test_p256dh_key",
      auth: "test_auth_secret",
      user_agent: "Mozilla/5.0 TestBrowser"
    }.merge(attrs))
  end

  def create_push_message(**attrs)
    PushMessage.create!({
      push_subscriber: attrs.key?(:push_subscriber) ? attrs.delete(:push_subscriber) : create_push_subscriber,
      title: "Test notification",
      body: "Test body",
      message_type: "communication"
    }.merge(attrs))
  end

  # Number of SQL queries the block runs (schema and cache lookups excluded).
  def count_queries(&block)
    counter = 0
    callback = ->(_name, _start, _finish, _id, payload) { counter += 1 unless %w[SCHEMA CACHE].include?(payload[:name]) }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &block)
    counter
  end
end
