require "test_helper"

# GS-27: one email per unread run, only while it's still unread.
class MissedMessagesNotificationJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  setup do
    @request = item_requests(:one)
    @owner = @request.owner         # users(:one)
    @requester = @request.requester # users(:two)
  end

  def chat(author, content = "Hello")
    @request.messages.create!(user: author, content: content)
  end

  test "emails the recipient about every message they haven't read" do
    first = chat(@owner, "Is Saturday OK?")
    chat(@owner, "Or Sunday?")

    assert_emails 1 do
      MissedMessagesNotificationJob.perform_now(first.id)
    end

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ @requester.email_address ], mail.to
    assert_equal "You have 2 unread messages about #{@request.item.title}", mail.subject
    assert UserNotification.exists?(user: @requester, notifiable: first, kind: UserNotification::KIND_MISSED_MESSAGES)
  end

  test "sends nothing once the recipient has read the messages" do
    first = chat(@owner)
    ItemRequestService.new(@request).mark_messages_read!(@requester, first.id)

    assert_no_emails do
      MissedMessagesNotificationJob.perform_now(first.id)
    end
  end

  test "only the run's oldest unread message sends, so a run gets one email" do
    first = chat(@owner, "First")
    second = chat(@owner, "Second")

    assert_no_emails { MissedMessagesNotificationJob.perform_now(second.id) }
    assert_emails(1) { MissedMessagesNotificationJob.perform_now(first.id) }
  end

  test "running again never sends a second email" do
    first = chat(@owner)

    assert_emails(1) do
      2.times { MissedMessagesNotificationJob.perform_now(first.id) }
    end
  end

  test "status-change events are left out of the email" do
    first = chat(@owner, "See you then")
    @request.messages.create!(user: @owner, request_transition_status: :accepted, content: "Accepted note")

    MissedMessagesNotificationJob.perform_now(first.id)

    assert_equal "You have 1 unread message about #{@request.item.title}", ActionMailer::Base.deliveries.last.subject
  end

  test "does nothing for a deleted message" do
    assert_no_emails { MissedMessagesNotificationJob.perform_now(0) }
  end
end
