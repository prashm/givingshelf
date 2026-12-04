require "test_helper"

class ItemRequestChatChannelTest < ActionCable::Channel::TestCase
  include ActiveJob::TestHelper

  test "accepts a message while the request is live" do
    request = item_requests(:one)
    stub_connection current_user: users(:one)
    subscribe item_request_id: request.id

    assert_difference -> { request.messages.count }, 1 do
      perform :receive, "content" => "When can you pick it up?"
    end
  end

  test "refuses messages once the request is closed" do
    request = item_requests(:one)
    request.update_columns(status: :cancelled)
    stub_connection current_user: users(:one)
    subscribe item_request_id: request.id

    assert_no_difference -> { Message.count } do
      perform :receive, "content" => "Anyone there?"
    end
    assert_equal({ "type" => "error", "message" => "This conversation is closed" }, transmissions.last)
  end

  test "emails the recipient when they don't have the chat open" do
    request = item_requests(:one)
    stub_connection current_user: users(:one)
    subscribe item_request_id: request.id

    assert_enqueued_with(job: MessageNotificationJob) do
      perform :receive, "content" => "Still available?"
    end
  end

  test "doesn't email the recipient while they have the chat open" do
    request = item_requests(:one)
    mark_present(request, users(:two))
    stub_connection current_user: users(:one)
    subscribe item_request_id: request.id

    assert_no_enqueued_jobs(only: MessageNotificationJob) do
      perform :receive, "content" => "Still available?"
    end
  end

  test "emails the recipient once their open chat has gone quiet" do
    request = item_requests(:one)
    mark_present(request, users(:two))
    stub_connection current_user: users(:one)
    subscribe item_request_id: request.id

    travel ItemRequestPresenceChannel::STALE_AFTER + 1.second do
      assert_enqueued_with(job: MessageNotificationJob) do
        perform :receive, "content" => "Still available?"
      end
    end
  end

  private

  # Records `user` as having the request's chat open, as their presence subscription does.
  def mark_present(request, user)
    ItemRequestPresenceChannel.store.touch(request.id, "#{user.id}:window", Time.current)
  end
end
