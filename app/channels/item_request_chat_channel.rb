class ItemRequestChatChannel < ApplicationCable::Channel
  def subscribed
    @item_request = ItemRequest.find(params[:item_request_id])

    unless can_access_chat?
      reject
      return
    end

    stream_from "item_request_#{params[:item_request_id]}"
  end

  def unsubscribed
    # Any cleanup needed when channel is unsubscribed
  end

  def receive(data)
    @item_request = ItemRequest.find(params[:item_request_id])

    unless can_access_chat?
      transmit({ type: "error", message: "Not authorized" })
      return
    end

    unless @item_request.message_thread_writable?
      transmit({ type: "error", message: "This conversation is closed" })
      return
    end

    content = data["content"].to_s.strip
    if content.blank? || content.length > 1000
      transmit({ type: "error", message: "Invalid message content" })
      return
    end

    message = @item_request.messages.create!(
      user: current_user,
      content: content
    )

    # Broadcast to all subscribers
    ActionCable.server.broadcast(
      "item_request_#{params[:item_request_id]}",
      { type: "message", message: ItemRequestService.message_json(message) }
    )

    # Email the recipient later if they haven't read it by then (GS-27)
    ItemRequestService.new(@item_request).queue_missed_messages_check!(message)
  end

  # The client has shown this user the thread up to message `up_to_id` (GS-27).
  def mark_read(data)
    @item_request = ItemRequest.find(params[:item_request_id])
    return unless can_access_chat?

    up_to_id = Integer(data["up_to_id"], exception: false)
    return unless up_to_id&.positive?

    ItemRequestService.new(@item_request).mark_messages_read!(current_user, up_to_id)
  end

  def typing(data)
    @item_request = ItemRequest.find(params[:item_request_id])

    unless can_access_chat?
      transmit({ type: "error", message: "Not authorized" })
      return
    end

    is_typing = data["is_typing"] != false # Default to true if not specified

    # Broadcast typing status to all subscribers
    ActionCable.server.broadcast(
      "item_request_#{params[:item_request_id]}",
      {
        type: "typing",
        user_id: current_user.id,
        user_name: current_user.display_name,
        is_typing: is_typing
      }
    )
  end

  private

  def can_access_chat?
    return false unless current_user
    @item_request.requester == current_user || @item_request.owner == current_user
  end
end
