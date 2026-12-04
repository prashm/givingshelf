require "securerandom"

# Tracks who has an item request's chat open, so ItemRequestChatChannel can skip the new-message
# email when the recipient is already looking at the conversation.
#
# Presence is tracked per subscription (one per open chat window, tab or device), not per user:
# each subscription is a member "<user_id>:<subscription_id>" scored by when it was last seen.
# The client refreshes its own member with a heartbeat while the chat is open. A user is active
# while any of their subscriptions was seen within STALE_AFTER, so closing one of two tabs leaves
# them active, and a subscription that vanished without unsubscribing (a crashed browser, a lost
# network) stops counting once its heartbeats stop.
class ItemRequestPresenceChannel < ApplicationCable::Channel
  REDIS_KEY_PREFIX = "item_request_presence"
  # The client heartbeats every 30s (ChatSection.js); this allows for two missed beats.
  STALE_AFTER = 90.seconds

  # Presence store backed by a Redis sorted set per item request.
  class RedisStore
    def initialize(redis)
      @redis = redis
    end

    def touch(item_request_id, member, at)
      key = key_for(item_request_id)
      @redis.multi do |tx|
        tx.zadd(key, at.to_f, member)
        tx.zremrangebyscore(key, "-inf", "(#{(at - STALE_AFTER).to_f}")
        tx.expire(key, (STALE_AFTER * 2).to_i)
      end
    end

    def remove(item_request_id, member)
      @redis.zrem(key_for(item_request_id), member)
    end

    def active_members(item_request_id, now)
      @redis.zrangebyscore(key_for(item_request_id), (now - STALE_AFTER).to_f, "+inf")
    end

    private

    def key_for(item_request_id)
      "#{REDIS_KEY_PREFIX}:#{item_request_id}"
    end
  end

  # In-process presence store, used when Redis is unavailable (local development) and in tests.
  # It only sees subscriptions in its own process, so it is not suitable for multiple workers.
  class MemoryStore
    def initialize
      @entries = {} # item_request_id => { member => last_seen }
      @mutex = Mutex.new
    end

    def touch(item_request_id, member, at)
      @mutex.synchronize do
        entries = (@entries[item_request_id.to_i] ||= {})
        entries[member] = at
        entries.delete_if { |_, seen| seen < at - STALE_AFTER }
      end
    end

    def remove(item_request_id, member)
      @mutex.synchronize do
        entries = @entries[item_request_id.to_i]
        next unless entries

        entries.delete(member)
        @entries.delete(item_request_id.to_i) if entries.empty?
      end
    end

    def active_members(item_request_id, now)
      @mutex.synchronize do
        entries = @entries[item_request_id.to_i] || {}
        entries.select { |_, seen| seen >= now - STALE_AFTER }.keys
      end
    end
  end

  class << self
    attr_writer :store

    def store
      @store ||= build_store
    end

    def is_user_active?(item_request_id, user_id)
      active_user_ids(item_request_id).include?(user_id.to_i)
    end

    def active_user_ids(item_request_id)
      store.active_members(item_request_id, Time.current).map { |member| member.split(":").first.to_i }.uniq
    end

    private

    def build_store
      redis = Redis.new(url: redis_url)
      redis.ping
      RedisStore.new(redis)
    rescue => e
      Rails.logger.warn "Redis unavailable for chat presence (#{e.message}). Using in-memory fallback."
      MemoryStore.new
    end

    def redis_url
      cable_config = ActionCable.server.config.cable rescue nil
      cable_config&.dig(:url) || ENV.fetch("REDIS_URL", "redis://localhost:6379/1")
    end
  end

  def subscribed
    @item_request = ItemRequest.find(params[:item_request_id])

    unless can_access_chat?
      reject
      return
    end

    @presence_member = "#{current_user.id}:#{SecureRandom.uuid}"
    stream_from "item_request_presence_#{params[:item_request_id]}"

    track_user_active
    broadcast_presence_update
  end

  def unsubscribed
    return unless @presence_member

    self.class.store.remove(@item_request.id, @presence_member)
    broadcast_presence_update
  rescue => e
    Rails.logger.warn "Failed to untrack chat presence: #{e.message}"
  end

  # Called by the client every 30s while the chat is open.
  def heartbeat
    track_user_active if @presence_member && can_access_chat?
  end

  private

  def can_access_chat?
    return false unless current_user
    @item_request.requester == current_user || @item_request.owner == current_user
  end

  def track_user_active
    self.class.store.touch(@item_request.id, @presence_member, Time.current)
  rescue => e
    Rails.logger.warn "Failed to track chat presence: #{e.message}"
  end

  def broadcast_presence_update
    active_users = User.where(id: self.class.active_user_ids(@item_request.id))

    ActionCable.server.broadcast(
      "item_request_presence_#{params[:item_request_id]}",
      {
        type: "presence",
        users: active_users.map { |user| { id: user.id, name: user.display_name } }
      }
    )
  rescue => e
    Rails.logger.warn "Failed to broadcast chat presence: #{e.message}"
  end
end
