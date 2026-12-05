# Preview at http://localhost:3000/rails/mailers/message_mailer (GS-27).
# Uses the first request with an owner and unsaved messages, so nothing is written.
class MessageMailerPreview < ActionMailer::Preview
  def missed_messages = preview_with(2)
  def missed_messages_with_earlier_ones = preview_with(MessageMailer::MAX_LISTED + 3)

  private

  def preview_with(count)
    request = ItemRequest.where.not(owner_id: nil).first
    messages = (1..count).map do |n|
      request.messages.build(user: request.owner, content: "Message #{n}: would Saturday morning work for the pickup?")
    end
    MessageMailer.missed_messages(request.requester, request, messages)
  end
end
