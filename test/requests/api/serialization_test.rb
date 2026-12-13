# frozen_string_literal: true

require 'test_helper'

# Serialization and hidden secrets after the 2026-12-13 decisions (docs/BEHAVIOUR_INVENTORY.md,
# MDA-106, MDA-116..MDA-118, MDA-120, MDA-125; #24).
class SerializationTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @headers = auth_headers_for(@user).merge('Content-Type' => 'application/json', 'Accept' => 'application/json')
  end

  test "MDA-106 the gem's own model shapes" do
    # (a subset: other tests' anonymous subclasses may add to the shared class attribute)
    assert_empty %i[lock_version updated_at] - User.json_attrs[:except]
    assert_equal [:roles], User.json_attrs[:include]
    assert_empty %i[p256dh auth] - PushSubscriber.json_attrs[:except]
    assert_equal({ user: { only: %i[id email name surname] } }, PushSubscriber.json_attrs[:include])
    assert_equal %i[p256dh auth], PushSubscriber.write_only_attributes
    assert_equal({ sender: { only: %i[id email name surname] } }, PushMessage.json_attrs[:include])
    assert_equal :destroy, User.reflect_on_association(:used_tokens).options[:dependent]
  end

  test 'MDA-116 a secret-named column is hidden by default: used_tokens.token through CRUD, includes and Ransack' do
    with_env('ALLOW_MULTISESSIONS' => 'false') { JsonWebToken.encode(user_id: @user.id) }

    get '/api/v2/used_tokens', headers: @headers
    assert_response :ok
    assert_not response.parsed_body.first.key?('token')

    get '/api/v2/users?a[include][]=used_tokens&a[only][]=id', headers: @headers.except('Content-Type')
    assert_not response.parsed_body.find { |u| u['id'] == @user.id }['used_tokens'].first.key?('token')

    get '/api/v2/users?count=true&q[used_tokens_token_start]=eyJ', headers: @headers.except('Content-Type')
    assert_equal({ 'count' => User.count }, response.parsed_body)
  end

  test 'MDA-117 only associations to ApplicationRecord models are ransackable' do
    assert_not_includes Role.ransackable_associations, 'rich_text_rich_content'
    assert_not_includes Role.ransackable_associations, 'assets_attachments'
    assert_includes Role.ransackable_associations, 'users'

    get '/api/v2/roles', params: { q: { rich_text_rich_content_body_cont: 'a' } },
                         headers: @headers.except('Content-Type')
    assert_includes [200, 404], response.status
  end

  test 'MDA-118 ransackable attributes are columns and ransackers minus hidden secrets' do
    assert_includes User.ransackable_attributes, 'email'
    assert_not_includes User.ransackable_attributes, 'encrypted_password'
  end

  test 'MDA-120 a json_attrs that raises is logged and serializes with {}' do
    log = StringIO.new
    Rails.stub(:logger, ActiveSupport::Logger.new(log)) do
      Role.stub(:json_attrs, -> { raise 'broken json_attrs' }) do
        get '/api/v2/roles?always_ok=true', headers: @headers
      end
    end

    assert_response :ok
    assert_includes log.string, 'broken json_attrs'
  end

  test 'MDA-125 smart_merge deep-merges and extends arrays' do
    assert_equal({ except: %i[a b], include: { x: { only: [:id] } } },
                 ModelDrivenApi.smart_merge({ except: [:a], include: { x: { only: [:id] } } }, { except: [:b] }))
  end
end
