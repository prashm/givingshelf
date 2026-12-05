# Emails a chat participant about messages they haven't read (GS-27). Instead of one email per
# message, ItemRequestService#queue_missed_messages_check! schedules this job DELAY after the first
# message of an unread run, with that message's id. If the recipient reads the thread in the
# meantime (in any window or device), there's nothing to send.
#
# - It only sends for the run's first message, and only while that message is still the oldest
#   unread one, so one run gets one email even if two messages arrive at the same moment.
# - The email covers every chat message the recipient hasn't read yet, and is recorded in
#   UserNotification against the run's first message (see ApplicationJob#send_once), so a retry
#   never sends it twice.
class MissedMessagesNotificationJob < ApplicationJob
  queue_as :default

  DELAY = 10.minutes

  retry_on(*MAIL_DELIVERY_ERRORS, wait: :polynomially_longer, attempts: 5)

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil? || message.transition? || message.read_at

    request = message.item_request
    recipient = request.other_participant(message.user)
    return if recipient.nil?

    unread = request.messages.chat.unread.where.not(user_id: recipient.id).order(:created_at, :id).includes(:user).to_a
    return unless unread.first == message

    send_once(recipient, message, UserNotification::KIND_MISSED_MESSAGES) do
      MessageMailer.missed_messages(recipient, request, unread)
    end
  end
end
