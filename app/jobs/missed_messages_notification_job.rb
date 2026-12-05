# Emails a chat participant about messages they haven't read (GS-27). Instead of emailing when a
# message arrives, ItemRequestService#queue_missed_messages_check! schedules this job DELAY after
# each chat message, with that message's id. If the recipient reads the thread in the meantime (in
# any window or device), there's nothing to send.
#
# - It sends only while its message is still unread, and only if the recipient hasn't already
#   been emailed about any message they still haven't read. So a run of unread messages gets one
#   email, from the check of its first message, and nothing more is sent until the recipient reads
#   the thread. A run whose first check never ran (a lost job, or messages from before this
#   existed) still gets its email from the next message's check.
# - The email covers every chat message the recipient hasn't read yet, and is recorded in
#   UserNotification against this job's message (see ApplicationJob#send_once), so a retry never
#   sends it twice.
# - The check and the send hold a lock on the request, so checks of two messages that run at the
#   same moment can't both send.
class MissedMessagesNotificationJob < ApplicationJob
  queue_as :default

  DELAY = 10.minutes

  retry_on(*MAIL_DELIVERY_ERRORS, wait: :polynomially_longer, attempts: 5)

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil? || message.transition?

    request = message.item_request
    recipient = request.other_participant(message.user)
    return if recipient.nil?

    request.with_lock do
      return if message.reload.read_at

      unread = request.messages.chat.unread.where.not(user_id: recipient.id).order(:created_at, :id).includes(:user).to_a
      return if already_emailed_about?(recipient, unread)

      send_once(recipient, message, UserNotification::KIND_MISSED_MESSAGES) do
        MessageMailer.missed_messages(recipient, request, unread)
      end
    end
  end

  private

  def already_emailed_about?(recipient, unread)
    UserNotification.exists?(user: recipient, kind: UserNotification::KIND_MISSED_MESSAGES,
      notifiable_type: "Message", notifiable_id: unread.map(&:id))
  end
end
