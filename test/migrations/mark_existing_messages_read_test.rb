require "test_helper"
require Rails.root.join("db/migrate/20261204200000_mark_existing_messages_read")

class MarkExistingMessagesReadTest < ActiveSupport::TestCase
  test "marks unread messages read as of when they were sent, and leaves read ones alone" do
    request = item_requests(:one)
    sent_at = 2.days.ago.change(usec: 0)
    unread = request.messages.create!(user: users(:one), content: "Never marked read", created_at: sent_at)
    read_at = 1.day.ago.change(usec: 0)
    read = request.messages.create!(user: users(:one), content: "Already read", read_at: read_at)

    ActiveRecord::Base.connection.execute(MarkExistingMessagesRead.backfill_sql)

    assert_equal sent_at, unread.reload.read_at
    assert_equal read_at, read.reload.read_at
  end
end
