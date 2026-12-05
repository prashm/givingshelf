require "test_helper"

# GS-27: the "messages you may have missed" email.
class MessageMailerTest < ActionMailer::TestCase
  setup do
    @request = item_requests(:one)
    @owner = @request.owner         # users(:one)
    @requester = @request.requester # users(:two)
  end

  def chats(count)
    (1..count).map { |n| @request.messages.create!(user: @owner, content: "Message number #{n}") }
  end

  test "quotes the unread messages and links to the request" do
    mail = MessageMailer.missed_messages(@requester, @request, chats(2))
    body = mail.body.to_s

    assert_equal [ @requester.email_address ], mail.to
    assert_equal "You have 2 unread messages about #{@request.item.title}", mail.subject
    assert_includes body, @owner.display_name
    assert_includes body, "Message number 1"
    assert_includes body, "Message number 2"
    assert_includes body, "item_request_details?id=#{@request.id}"
    assert_not_includes body, "earlier"
  end

  test "quotes only the latest few and counts the earlier ones" do
    mail = MessageMailer.missed_messages(@requester, @request, chats(MessageMailer::MAX_LISTED + 2))
    body = mail.body.to_s

    assert_equal "You have 7 unread messages about #{@request.item.title}", mail.subject
    assert_not_includes body, "Message number 1"
    assert_not_includes body, "Message number 2"
    assert_includes body, "Message number 3"
    assert_includes body, "Message number 7"
    assert_includes body, "2 earlier messages"
  end
end
