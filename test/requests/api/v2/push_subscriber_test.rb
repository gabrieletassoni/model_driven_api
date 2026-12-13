require "test_helper"

class Api::V2::PushSubscriberTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user)
    ThecoreSettings::Setting.find_or_create_by!(ns: "vapid", key: "public_key") do |s|
      s.raw = "test_vapid_public_key_base64"
      s.kind = "string"
    end
    @subscription_params = {
      endpoint: "https://push.example.com/test-endpoint-#{SecureRandom.hex(8)}",
      p256dh: "test_p256dh_key",
      auth: "test_auth_secret",
      user_agent: "Mozilla/5.0 TestBrowser"
    }
  end

  def json_headers = @headers.merge("Content-Type" => "application/json")

  def subscribe
    post "/api/v2/push_subscribers/custom_action/subscribe", params: @subscription_params.to_json, headers: json_headers
  end

  def subscribed
    PushSubscriber.find_by(endpoint: @subscription_params[:endpoint])
  end

  def with_dispatch_stubbed(&)
    ThecoreBackendCommons::PushNotificationService.stub(:dispatch, ->(_sub, message) { message }, &)
  end

  # Runs the block with PushDispatchJob.perform_later stubbed, returning how many times it was called.
  def count_perform_later
    calls = 0
    counter = lambda do |*|
      calls += 1
      nil
    end
    PushDispatchJob.stub(:perform_later, counter) { yield }
    calls
  end

  def send_push(params)
    post "/api/v2/push_subscribers/custom_action/send_push", params: params.to_json, headers: json_headers
  end

  def broadcast_push(params)
    post "/api/v2/push_subscribers/custom_action/broadcast_push", params: params.to_json, headers: json_headers
  end

  def acknowledge(params)
    post "/api/v2/push_subscribers/custom_action/acknowledge", params: params.to_json, headers: json_headers
  end

  # GET /api/v2/push_subscribers/custom_action/vapid_public_key

  test "MDA-075 GET v2 vapid_public_key returns HTTP 200 without authentication" do
    get "/api/v2/push_subscribers/custom_action/vapid_public_key"
    assert_response :ok
  end

  test "MDA-075 GET v2 vapid_public_key returns the VAPID public key" do
    get "/api/v2/push_subscribers/custom_action/vapid_public_key"
    json = JSON.parse(response.body)
    assert_equal "test_vapid_public_key_base64", json["vapid_public_key"]
  end

  test "MDA-075 GET v2 vapid_public_key also works with authentication" do
    get "/api/v2/push_subscribers/custom_action/vapid_public_key", headers: @headers
    assert_response :ok
  end

  # GET /api/v3/push_subscribers/custom_action/vapid_public_key

  test "MDA-075 GET v3 vapid_public_key returns HTTP 200 without authentication" do
    get "/api/v3/push_subscribers/custom_action/vapid_public_key"
    assert_response :ok
  end

  test "MDA-075 GET v3 vapid_public_key returns the VAPID public key" do
    get "/api/v3/push_subscribers/custom_action/vapid_public_key"
    json = JSON.parse(response.body)
    assert_equal "test_vapid_public_key_base64", json["vapid_public_key"]
  end

  # POST /api/v2/push_subscribers/custom_action/subscribe

  test "MDA-076 subscribe returns HTTP 201 when creating a new subscription" do
    subscribe
    assert_response :created
  end

  test "MDA-076 subscribe creates a PushSubscriber record" do
    assert_difference("PushSubscriber.count", 1) { subscribe }
  end

  test "MDA-076 subscribe associates the subscriber with the current user" do
    subscribe
    assert_equal @user, subscribed.user
  end

  def subscribe_again_setup
    PushSubscriber.subscribe_for(
      @user,
      endpoint: @subscription_params[:endpoint],
      p256dh: "old_key",
      auth: "old_auth",
      user_agent: "OldBrowser"
    )
  end

  test "MDA-076 subscribe when subscribing again with the same endpoint returns HTTP 200 (update, not create)" do
    subscribe_again_setup
    subscribe
    assert_response :ok
  end

  test "MDA-076 subscribe when subscribing again with the same endpoint does not create a new record" do
    subscribe_again_setup
    assert_no_difference("PushSubscriber.count") { subscribe }
  end

  test "MDA-076 subscribe when subscribing again with the same endpoint updates p256dh and auth on the existing record" do
    subscribe_again_setup
    subscribe
    assert_equal "test_p256dh_key", subscribed.p256dh
    assert_equal "test_auth_secret", subscribed.auth
  end

  def expired_subscriber_setup
    sub = PushSubscriber.subscribe_for(
      @user,
      endpoint: @subscription_params[:endpoint],
      p256dh: "old_key",
      auth: "old_auth"
    )
    sub.expire!
  end

  test "MDA-076 subscribe when re-subscribing on an expired subscriber returns HTTP 200" do
    expired_subscriber_setup
    subscribe
    assert_response :ok
  end

  test "MDA-076 subscribe when re-subscribing on an expired subscriber resets expired_at to nil" do
    expired_subscriber_setup
    subscribe
    assert_nil subscribed.expired_at
  end

  test "MDA-076 subscribe returns 401 without authentication" do
    post "/api/v2/push_subscribers/custom_action/subscribe",
      params: @subscription_params.to_json,
      headers: {"Content-Type" => "application/json"}
    assert_response :unauthorized
  end

  test "MDA-076 subscribe when user is non-admin (no PushSubscriber CanCan permission) returns 201 (subscribe must succeed regardless of CanCan model permissions)" do
    # Temporarily remove the suite-wide `can :manage, :all` patch so the
    # controller's CanCan check reflects real production abilities.
    original_initialize = Ability.instance_method(:initialize)
    Ability.define_method(:initialize) { |_user| nil }
    begin
      subscribe
    ensure
      Ability.define_method(:initialize, original_initialize)
    end
    assert_response :created
  end

  # POST /api/v2/push_subscribers/custom_action/send_push (single)

  test "MDA-077 send_push (single) returns 201 when subscriber is active and params are valid" do
    subscriber = create_push_subscriber(user: @user)
    with_dispatch_stubbed { send_push(push_subscriber_id: subscriber.id, title: "Hello", body: "World") }
    assert_response :created
  end

  test "MDA-077 send_push (single) creates a PushMessage record" do
    subscriber = create_push_subscriber(user: @user)
    with_dispatch_stubbed do
      assert_difference("PushMessage.count", 1) do
        send_push(push_subscriber_id: subscriber.id, title: "Hello", body: "World")
      end
    end
  end

  test "MDA-077 send_push (single) returns 404 when subscriber is not found" do
    with_dispatch_stubbed { send_push(push_subscriber_id: 0, title: "Hello", body: "World") }
    assert_response :not_found
  end

  test "MDA-077 send_push (single) returns 422 when title is missing" do
    subscriber = create_push_subscriber(user: @user)
    with_dispatch_stubbed { send_push(push_subscriber_id: subscriber.id, body: "World") }
    assert_response :unprocessable_entity
  end

  # POST /api/v2/push_subscribers/custom_action/send_push (bulk)

  test "MDA-078 send_push (bulk) returns 201 with created and failed arrays" do
    subscriber1 = create_push_subscriber(user: @user)
    subscriber2 = create_push_subscriber(user: @user)
    count_perform_later { send_push(push_subscriber_ids: [subscriber1.id, subscriber2.id, 0], title: "Bulk", body: "Message") }
    assert_response :created
    json = JSON.parse(response.body)
    assert_equal 2, json["created"].length
    assert_equal [0], json["failed"]
  end

  test "MDA-078 send_push (bulk) creates a PushMessage for each valid subscriber" do
    subscriber1 = create_push_subscriber(user: @user)
    subscriber2 = create_push_subscriber(user: @user)
    count_perform_later do
      assert_difference("PushMessage.count", 2) do
        send_push(push_subscriber_ids: [subscriber1.id, subscriber2.id], title: "Bulk", body: "Message")
      end
    end
  end

  test "MDA-078 send_push (bulk) enqueues a PushDispatchJob for each valid subscriber" do
    subscriber1 = create_push_subscriber(user: @user)
    subscriber2 = create_push_subscriber(user: @user)
    calls = count_perform_later do
      send_push(push_subscriber_ids: [subscriber1.id, subscriber2.id], title: "Bulk", body: "Message")
    end
    assert_equal 2, calls
  end

  test "MDA-078 send_push (bulk) returns empty created and all ids in failed when no subscribers are active" do
    count_perform_later { send_push(push_subscriber_ids: [0, 99999], title: "Bulk", body: "Message") }
    assert_response :created
    json = JSON.parse(response.body)
    assert_empty json["created"]
    assert_equal [0, 99999].sort, json["failed"].sort
  end

  test "MDA-078 send_push (bulk) returns 422 when title is missing" do
    subscriber1 = create_push_subscriber(user: @user)
    count_perform_later { send_push(push_subscriber_ids: [subscriber1.id], body: "Message") }
    assert_response :unprocessable_entity
  end

  test "MDA-078 send_push (bulk) returns 422 when body is missing" do
    subscriber1 = create_push_subscriber(user: @user)
    count_perform_later { send_push(push_subscriber_ids: [subscriber1.id], title: "Bulk") }
    assert_response :unprocessable_entity
  end

  # POST /api/v2/push_subscribers/custom_action/broadcast_push

  def broadcast_setup
    @subscriber1 = create_push_subscriber(user: @user)
    @subscriber2 = create_push_subscriber(user: @user)
  end

  test "MDA-079 broadcast_push returns 201 with enqueued count" do
    broadcast_setup
    count_perform_later { broadcast_push(title: "Broadcast", body: "Message") }
    assert_response :created
    json = JSON.parse(response.body)
    assert_equal 2, json["enqueued"]
  end

  test "MDA-079 broadcast_push creates a PushMessage for each active subscriber" do
    broadcast_setup
    count_perform_later do
      assert_difference("PushMessage.count", 2) { broadcast_push(title: "Broadcast", body: "Message") }
    end
  end

  test "MDA-079 broadcast_push enqueues a PushDispatchJob for each active subscriber" do
    broadcast_setup
    calls = count_perform_later { broadcast_push(title: "Broadcast", body: "Message") }
    assert_equal 2, calls
  end

  test "MDA-079 broadcast_push returns enqueued: 0 when no active subscribers exist" do
    broadcast_setup
    @subscriber1.expire!
    @subscriber2.expire!
    count_perform_later { broadcast_push(title: "Broadcast", body: "Message") }
    assert_response :created
    json = JSON.parse(response.body)
    assert_equal 0, json["enqueued"]
  end

  test "MDA-079 broadcast_push skips expired subscribers" do
    broadcast_setup
    @subscriber1.expire!
    count_perform_later { broadcast_push(title: "Broadcast", body: "Message") }
    json = JSON.parse(response.body)
    assert_equal 1, json["enqueued"]
  end

  test "MDA-079 broadcast_push returns 422 when title is missing" do
    broadcast_setup
    count_perform_later { broadcast_push(body: "Message") }
    assert_response :unprocessable_entity
  end

  test "MDA-079 broadcast_push returns 422 when body is missing" do
    broadcast_setup
    count_perform_later { broadcast_push(title: "Broadcast") }
    assert_response :unprocessable_entity
  end

  # POST /api/v2/push_subscribers/custom_action/acknowledge

  def acknowledge_message
    create_push_message(push_subscriber: create_push_subscriber(user: @user))
  end

  test "MDA-080 acknowledge sets received_at when received: true is passed" do
    message = acknowledge_message
    acknowledge(push_message_id: message.id, received: true)
    assert_response :ok
    assert_not_nil message.reload.received_at
  end

  test "MDA-080 acknowledge sets read_at when read: true is passed" do
    message = acknowledge_message
    acknowledge(push_message_id: message.id, read: true)
    assert_response :ok
    assert_not_nil message.reload.read_at
  end

  test "MDA-080 acknowledge returns 404 when message is not found" do
    acknowledge(push_message_id: 0, received: true)
    assert_response :not_found
  end

  test "MDA-080 acknowledge returns a serializable body using PushMessage json_attrs, not PushSubscriber's" do
    message = acknowledge_message
    acknowledge(push_message_id: message.id, received: true, read: true)
    assert_response :ok
    json = JSON.parse(response.body)
    assert json.key?("title")
    assert_not json.key?("user")
  end
end
