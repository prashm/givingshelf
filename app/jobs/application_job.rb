require "net/smtp"

class ApplicationJob < ActiveJob::Base
  # The mail server being briefly unreachable. Email jobs retry on these; that's safe when each
  # email goes through send_once, which records it and skips it on a retry.
  MAIL_DELIVERY_ERRORS = [
    Net::OpenTimeout, Net::ReadTimeout, Net::SMTPServerBusy, Errno::ECONNREFUSED, Errno::ECONNRESET
  ].freeze

  # Automatically retry jobs that encountered a deadlock
  # retry_on ActiveRecord::Deadlocked

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError

  private

  # Sends the mail the block builds, unless `user` was already sent this one. The record and the
  # send share a transaction: if sending fails, the record rolls back and the job fails, so a retry
  # sends it. The unique index on the record stops a second or parallel run from sending it again.
  def send_once(user, notifiable, kind)
    UserNotification.transaction do
      UserNotification.create!(user: user, notifiable: notifiable, kind: kind, sent_at: Time.current)
      yield.deliver_now
    end
  rescue ActiveRecord::RecordNotUnique
    nil
  end
end
