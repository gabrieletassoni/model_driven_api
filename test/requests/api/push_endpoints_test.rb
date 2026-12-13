# frozen_string_literal: true

require 'test_helper'

# PushSubscriber endpoints after the 2026-12-13 decisions (docs/BEHAVIOUR_INVENTORY.md, MDA-076..MDA-081;
# #21, #24): abilities for send and broadcast, the caller as sender, acknowledge by the recipient only,
# a generic 500, subscription keys write-only.
class PushEndpointsTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user).merge('Content-Type' => 'application/json', 'Accept' => 'application/json')
  end

  def action(name, params)
    post("/api/v2/push_subscribers/custom_action/#{name}", params: params.to_json, headers: @headers)
  end

  def with_ability(rules, &)
    ability = Object.new.extend(CanCan::Ability)
    ability.instance_exec(@user, &rules)
    Ability.stub(:new, ->(*) { ability }, &)
  end

  def no_dispatch(&) = ThecoreBackendCommons::PushNotificationService.stub(:dispatch, ->(_s, m) { m }, &)

  def no_jobs(&) = PushDispatchJob.stub(:perform_later, ->(*) {}, &)

  test 'MDA-076 subscribe answers the subscriber without p256dh and auth' do
    action(:subscribe, endpoint: 'https://push.example.com/x', p256dh: 'k', auth: 'a', user_agent: 'UA')

    assert_response :created
    assert_not response.parsed_body.key?('p256dh')
    assert_not response.parsed_body.key?('auth')
    assert_equal({ 'id' => @user.id, 'email' => @user.email }, response.parsed_body['user'].slice('id', 'email'))
    assert_equal 'k', PushSubscriber.last.p256dh
  end

  test 'MDA-076 p256dh and auth are never readable through the API' do
    subscriber = create_push_subscriber(user: @user)
    get "/api/v2/push_subscribers/#{subscriber.id}", headers: @headers
    assert_not response.parsed_body.key?('p256dh')
    get "/api/v2/push_subscribers/#{subscriber.id}?a[only][]=auth&a[only][]=id", headers: @headers
    assert_equal({ 'id' => subscriber.id }, response.parsed_body)
    get "/api/v3/push_subscribers/#{subscriber.id}", headers: auth_headers_for(@user)
    assert_not response.parsed_body['data']['attributes'].key?('auth')
  end

  test 'MDA-077 send_push needs can :create, PushMessage and the sender is the caller' do
    subscriber = create_push_subscriber
    with_ability(proc { can :read, PushSubscriber }) do
      no_dispatch { action(:send_push, push_subscriber_id: subscriber.id, title: 't', body: 'b') }
      assert_response :forbidden
      assert_equal({ 'error' => 'You are not authorized to access this page.' }, response.parsed_body)
    end
    assert_equal 0, PushMessage.count

    no_dispatch do
      action(:send_push, push_subscriber_id: subscriber.id, title: 't', body: 'b', sender_user_id: create_user.id)
    end
    assert_response :created
    assert_equal @user.id, PushMessage.last.sender_user_id
  end

  test 'MDA-078 bulk send: the sender is the caller whatever sender_user_id says' do
    subscriber = create_push_subscriber
    no_jobs do
      action(:send_push, push_subscriber_ids: [subscriber.id, 9999], title: 't', body: 'b',
                         sender_user_id: create_user.id)
    end

    assert_response :created
    assert_equal [9999], response.parsed_body['failed']
    assert_equal [@user.id], PushMessage.pluck(:sender_user_id)
  end

  test 'MDA-079 broadcast_push needs can :broadcast_push, PushMessage' do
    create_push_subscriber
    with_ability(proc { can :create, PushMessage }) do
      no_jobs { action(:broadcast_push, title: 't', body: 'b') }
      assert_response :forbidden
    end
    with_ability(proc { can :broadcast_push, PushMessage }) do
      no_jobs { action(:broadcast_push, title: 't', body: 'b') }
      assert_response :created
      assert_equal({ 'enqueued' => 1 }, response.parsed_body)
    end
  end

  test 'MDA-080 only the recipient acknowledges; anyone else gets 404' do
    theirs = create_push_message
    action(:acknowledge, push_message_id: theirs.id, read: true)
    assert_response :not_found
    assert_equal({ 'error' => 'Message not found' }, response.parsed_body)
    assert_nil theirs.reload.read_at

    mine = create_push_message(push_subscriber: create_push_subscriber(user: @user))
    action(:acknowledge, push_message_id: mine.id, read: true)
    assert_response :ok
    assert_not_nil mine.reload.read_at
  end

  test 'MDA-081 an unexpected error in send or broadcast: generic 500, message logged with the request id' do
    subscriber = create_push_subscriber
    log = StringIO.new
    Rails.stub(:logger, ActiveSupport::Logger.new(log)) do
      ThecoreBackendCommons::PushNotificationService.stub(:dispatch, ->(*) { raise 'SMTP secret host' }) do
        post '/api/v2/push_subscribers/custom_action/send_push',
             params: { push_subscriber_id: subscriber.id, title: 't', body: 'b' }.to_json,
             headers: @headers.merge('X-Request-Id' => 'req-81')
      end
    end

    assert_response :internal_server_error
    assert_equal({ 'error' => 'Push could not be sent' }, response.parsed_body)
    assert_includes log.string, 'req-81'
    assert_includes log.string, 'SMTP secret host'
  end
end
