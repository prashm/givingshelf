# app/mailers/message_mailer.rb
class MessageMailer < ApplicationMailer
  # How many of the unread messages the email quotes; it counts the earlier ones.
  MAX_LISTED = 5

  # GS-27: the chat messages `recipient` hasn't read in `item_request`'s thread (oldest first), sent
  # by MissedMessagesNotificationJob a while after the first of them arrived.
  def missed_messages(recipient, item_request, messages)
    @recipient = recipient
    @request = item_request
    @item = item_request.item
    @count = messages.size
    @senders = messages.map { |message| message.user.display_name }.uniq.to_sentence
    @listed = messages.last(MAX_LISTED)
    @earlier_count = @count - @listed.size

    group = CommunityGroupService.preferred_group_for_item_and_user(@item, recipient)
    @action_url = CommunityGroupService.public_url_for(path: "/item_request_details?id=#{@request.id}", group: group)

    mail(
      to: recipient.email_address,
      subject: "You have #{@count} unread #{"message".pluralize(@count)} about #{@item.title}"
    )
  end
end
