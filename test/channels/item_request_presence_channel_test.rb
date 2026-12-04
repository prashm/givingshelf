require "test_helper"

class ItemRequestPresenceChannelTest < ActionCable::Channel::TestCase
  setup do
    @request = item_requests(:one) # owner: users(:one), requester: users(:two)
  end

  test "a participant is active once subscribed" do
    stub_connection current_user: users(:one)
    subscribe item_request_id: @request.id

    assert subscription.confirmed?
    assert ItemRequestPresenceChannel.is_user_active?(@request.id, users(:one).id)
    assert_not ItemRequestPresenceChannel.is_user_active?(@request.id, users(:two).id)
  end

  test "presence goes stale without heartbeats" do
    stub_connection current_user: users(:one)
    subscribe item_request_id: @request.id

    travel ItemRequestPresenceChannel::STALE_AFTER + 1.second do
      assert_not ItemRequestPresenceChannel.is_user_active?(@request.id, users(:one).id)
    end
  end

  test "heartbeats keep a long-open chat active" do
    stub_connection current_user: users(:one)
    subscribe item_request_id: @request.id

    # Ten minutes in an open chat, beating every 30 seconds as the client does.
    20.times do
      travel 30.seconds
      perform :heartbeat
    end

    assert ItemRequestPresenceChannel.is_user_active?(@request.id, users(:one).id)
  end

  test "unsubscribing marks the user inactive" do
    stub_connection current_user: users(:one)
    subscribe item_request_id: @request.id
    unsubscribe

    assert_not ItemRequestPresenceChannel.is_user_active?(@request.id, users(:one).id)
  end

  test "closing one of two windows keeps the user active" do
    stub_connection current_user: users(:one)
    subscribe item_request_id: @request.id
    first_window = subscription
    subscribe item_request_id: @request.id

    first_window.unsubscribe_from_channel

    assert ItemRequestPresenceChannel.is_user_active?(@request.id, users(:one).id)
  end

  test "presence is scoped to the item request" do
    stub_connection current_user: users(:one)
    subscribe item_request_id: @request.id

    assert_not ItemRequestPresenceChannel.is_user_active?(item_requests(:two).id, users(:one).id)
  end
end
