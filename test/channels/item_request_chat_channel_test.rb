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

  test "a message starts the wait for a missed-messages email" do
    request = item_requests(:one)
    stub_connection current_user: users(:one)
    subscribe item_request_id: request.id

    assert_enqueued_with(job: MissedMessagesNotificationJob) do
      perform :receive, "content" => "Still available?"
    end
  end

  test "mark_read marks the other participant's messages read up to the given one" do
    request = item_requests(:one)
    seen = request.messages.create!(user: users(:one), content: "Seen")
    unseen = request.messages.create!(user: users(:one), content: "Not seen yet")
    stub_connection current_user: users(:two)
    subscribe item_request_id: request.id

    perform :mark_read, "up_to_id" => seen.id

    assert seen.reload.read_at
    assert_nil unseen.reload.read_at
  end

  test "mark_read ignores a missing or invalid id" do
    request = item_requests(:one)
    message = request.messages.create!(user: users(:one), content: "Hello")
    stub_connection current_user: users(:two)
    subscribe item_request_id: request.id

    perform :mark_read, "up_to_id" => "abc"
    perform :mark_read, {}

    assert_nil message.reload.read_at
  end
end
