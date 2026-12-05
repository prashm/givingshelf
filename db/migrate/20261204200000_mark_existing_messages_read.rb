# GS-27 starts tracking which messages have been read (messages.read_at, never set before) and
# emails about messages still unread a while after they arrive. Marks every existing message read,
# as of when it was sent: those were already emailed one by one under the old scheme, and left
# unread they would make every current conversation look like an unread run that never ends, so
# new messages in it would never start a missed-messages email.
class MarkExistingMessagesRead < ActiveRecord::Migration[8.1]
  def self.backfill_sql
    "UPDATE messages SET read_at = created_at WHERE read_at IS NULL"
  end

  def up
    execute self.class.backfill_sql
  end

  def down
    # Nothing to undo: read_at was unused before this.
  end
end
