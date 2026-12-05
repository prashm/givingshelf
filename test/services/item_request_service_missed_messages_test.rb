require "test_helper"

# GS-27: read tracking, and when a chat message starts the wait for a missed-messages email.
class ItemRequestServiceMissedMessagesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @request = item_requests(:one)
    @owner = @request.owner         # users(:one)
    @requester = @request.requester # users(:two)
    @service = ItemRequestService.new(@request)
  end

  def chat(author, content = "Hello")
    @request.messages.create!(user: author, content: content)
  end

  test "the first unread message schedules a check after the delay" do
    freeze_time do
      message = chat(@owner)

      assert_enqueued_with(job: MissedMessagesNotificationJob, args: [ message.id ], at: MissedMessagesNotificationJob::DELAY.from_now) do
        @service.queue_missed_messages_check!(message)
      end
    end
  end

  test "later messages in the same unread run don't schedule another check" do
    @service.queue_missed_messages_check!(chat(@owner, "First"))

    assert_no_enqueued_jobs(only: MissedMessagesNotificationJob) do
      @service.queue_missed_messages_check!(chat(@owner, "Second"))
    end
  end

  test "a message after the recipient caught up starts a new run" do
    first = chat(@owner, "First")
    @service.mark_messages_read!(@requester, first.id)
    second = chat(@owner, "Second")

    assert_enqueued_with(job: MissedMessagesNotificationJob, args: [ second.id ]) do
      @service.queue_missed_messages_check!(second)
    end
  end

  test "the recipient's own unread messages don't hold back a check" do
    chat(@requester, "Unread by the owner")

    assert_enqueued_with(job: MissedMessagesNotificationJob) do
      @service.queue_missed_messages_check!(chat(@owner, "Reply"))
    end
  end

  test "status-change events don't schedule a check, and don't count as unread" do
    event = @request.messages.create!(user: @owner, request_transition_status: :accepted)

    assert_no_enqueued_jobs(only: MissedMessagesNotificationJob) do
      @service.queue_missed_messages_check!(event)
    end
    assert_enqueued_with(job: MissedMessagesNotificationJob) do
      @service.queue_missed_messages_check!(chat(@owner))
    end
  end

  test "nothing is scheduled when there's no one on the other side" do
    @request.update_columns(owner_id: nil)

    assert_no_enqueued_jobs(only: MissedMessagesNotificationJob) do
      @service.queue_missed_messages_check!(chat(@requester))
    end
  end

  test "marking read covers the other participant's messages up to the given one" do
    first = chat(@owner, "First")
    second = chat(@owner, "Second")
    later = chat(@owner, "Arrived after the reader looked")
    own = chat(@requester, "The reader's own message")

    @service.mark_messages_read!(@requester, second.id)

    assert first.reload.read_at
    assert second.reload.read_at
    assert_nil later.reload.read_at
    assert_nil own.reload.read_at
  end
end
