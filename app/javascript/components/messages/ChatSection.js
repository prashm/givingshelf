import React, { useState, useEffect, useRef } from 'react';
import { fetchChatMessages, describeRequestEvent, eventNote } from '../../lib/itemRequestsApi';
import { createSubscription } from '../../lib/actionCable';
import { linkifyText } from '../../lib/textUtils';
import { useTabTitleNotifier } from '../../hooks/useTabTitleNotifier';

const ROLE_LABELS = { requester: 'requester', owner: 'owner', donor: 'donor' };

const formatEventTime = (iso) => new Date(iso).toLocaleString([], {
  month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit'
});

/**
 * The request's message thread. Status changes appear in it as italic event lines; plain messages
 * as bubbles, each named with its author's role. When `writable` is false the input is off and
 * `closedNotice` explains why. `onEvent` runs when a status change arrives live.
 */
// historyVersion: changes whenever the request's status does, to reload the thread so the event for
// that change shows even if its live broadcast was missed.
const ChatSection = ({ itemRequestId, currentUser, otherUser, writable = true, closedNotice = null, onEvent, historyVersion }) => {
  const [messages, setMessages] = useState([]);
  const [newMessage, setNewMessage] = useState('');
  const [isSubscribed, setIsSubscribed] = useState(false);
  const [isPresenceSubscribed, setIsPresenceSubscribed] = useState(false);
  const [activeUsers, setActiveUsers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [sending, setSending] = useState(false);
  const [isOtherUserTyping, setIsOtherUserTyping] = useState(false);
  const messagesEndRef = useRef(null);
  const chatSubscriptionRef = useRef(null);
  const presenceSubscriptionRef = useRef(null);
  const heartbeatIntervalRef = useRef(null);
  // Newest message id in the thread, and the newest one reported to the server as read (GS-27)
  const latestMessageIdRef = useRef(0);
  const markedReadIdRef = useRef(0);
  const typingTimeoutRef = useRef(null);
  const typingIndicatorTimeoutRef = useRef(null);
  const onEventRef = useRef(onEvent);
  onEventRef.current = onEvent;
  // Flashes the tab title when the other person messages while this tab is in the background
  const notifyTabTitle = useTabTitleNotifier();

  // Reload the thread when the request's status changes (not on the first render: the effect below
  // loads it then), keeping any message that arrived live meanwhile.
  const loadedVersionRef = useRef(historyVersion);
  useEffect(() => {
    if (!itemRequestId || loadedVersionRef.current === historyVersion) return;
    loadedVersionRef.current = historyVersion;
    fetchChatMessages(itemRequestId)
      .then((history) => setMessages((prev) => {
        const ids = new Set(history.map((m) => m.id));
        return [...history, ...prev.filter((m) => !ids.has(m.id))];
      }))
      .catch((err) => console.error('Failed to reload messages:', err));
  }, [itemRequestId, historyVersion]);

  // Scroll to bottom when messages change
  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: 'smooth' });
  }, [messages]);

  // Tells the server this user has now seen the thread up to its newest message (GS-27), so they
  // aren't emailed about messages they've read. Only while the tab is visible: a message that
  // arrives in a background tab stays unread until the user comes back to it.
  const markRead = () => {
    const upToId = latestMessageIdRef.current;
    if (document.hidden || !chatSubscriptionRef.current || upToId <= markedReadIdRef.current) return;

    // perform() returns false when the socket is down; the `connected` callback retries then.
    if (chatSubscriptionRef.current.perform('mark_read', { up_to_id: upToId }) !== false) {
      markedReadIdRef.current = upToId;
    }
  };

  // Coming back to the tab reads what arrived while it was in the background
  useEffect(() => {
    const handleVisibilityChange = () => {
      if (!document.hidden) markRead();
    };
    document.addEventListener('visibilitychange', handleVisibilityChange);
    return () => document.removeEventListener('visibilitychange', handleVisibilityChange);
  }, []);

  // Fetch chat history and subscribe to channels on mount
  useEffect(() => {
    if (!itemRequestId || !currentUser) return;

    const initializeChat = async () => {
      try {
        setLoading(true);
        setError(null);

        // Fetch chat history
        const chatHistory = await fetchChatMessages(itemRequestId);
        setMessages(chatHistory);
        latestMessageIdRef.current = chatHistory.reduce((max, m) => Math.max(max, m.id), 0);

        // Subscribe to chat channel
        chatSubscriptionRef.current = createSubscription(
          {
            channel: 'ItemRequestChatChannel',
            item_request_id: itemRequestId
          },
          {
            connected: () => {
              setIsSubscribed(true);
              markRead();
            },
            received: (data) => {
              if (data.type === 'message' && data.message) {
                if (data.message.user_id !== currentUser.id) {
                  latestMessageIdRef.current = Math.max(latestMessageIdRef.current, data.message.id);
                  markRead();
                }
                setMessages(prev => (prev.some(m => m.id === data.message.id) ? prev : [...prev, data.message]));
                if (data.message.event && onEventRef.current) onEventRef.current(data.message);
                if (!data.message.event && data.message.user_id !== currentUser.id) notifyTabTitle();
              } else if (data.type === 'typing' && data.user_id === otherUser?.id) {
                // Handle typing indicator from other user
                if (data.is_typing) {
                  setIsOtherUserTyping(true);
                  // Clear existing timeout
                  if (typingIndicatorTimeoutRef.current) {
                    clearTimeout(typingIndicatorTimeoutRef.current);
                  }
                  // Auto-hide after 3 seconds if no new typing event
                  typingIndicatorTimeoutRef.current = setTimeout(() => {
                    setIsOtherUserTyping(false);
                  }, 3000);
                } else {
                  setIsOtherUserTyping(false);
                  if (typingIndicatorTimeoutRef.current) {
                    clearTimeout(typingIndicatorTimeoutRef.current);
                  }
                }
              } else if (data.type === 'error') {
                setError(data.message);
              }
            },
            disconnected: () => {
              setIsSubscribed(false);
            },
            rejected: () => {
              setError('Failed to connect to chat. Please refresh the page.');
            }
          }
        );

        // Subscribe to presence channel
        presenceSubscriptionRef.current = createSubscription(
          {
            channel: 'ItemRequestPresenceChannel',
            item_request_id: itemRequestId
          },
          {
            connected: () => {
              setIsPresenceSubscribed(true);
              // Keep this window marked as present while the chat is open
              startHeartbeat();
            },
            received: (data) => {
              if (data.type === 'presence' && data.users) {
                setActiveUsers(data.users.map(u => u.id));
              }
            },
            disconnected: () => {
              setIsPresenceSubscribed(false);
              setActiveUsers([]);
              // Action Cable resubscribes on reconnect, which restarts the heartbeat
              stopHeartbeat();
            },
            rejected: () => {
              console.warn('Presence channel subscription rejected');
              stopHeartbeat();
            }
          }
        );
      } catch (err) {
        console.error('Error initializing chat:', err);
        setError('Failed to load chat. Please refresh the page.');
      } finally {
        setLoading(false);
      }
    };

    initializeChat();

    // Cleanup on unmount
    return () => {
      if (chatSubscriptionRef.current) {
        chatSubscriptionRef.current.unsubscribe();
      }
      if (presenceSubscriptionRef.current) {
        presenceSubscriptionRef.current.unsubscribe();
      }
      stopHeartbeat();
      if (typingTimeoutRef.current) {
        clearTimeout(typingTimeoutRef.current);
      }
      if (typingIndicatorTimeoutRef.current) {
        clearTimeout(typingIndicatorTimeoutRef.current);
      }
    };
    // Keyed on ids, not the user objects: the parent rebuilds those on every request reload, which
    // would resubscribe (and could drop a broadcast) each time the status changes.
  }, [itemRequestId, currentUser?.id, otherUser?.id]);

  // Presence heartbeat: while the presence subscription is connected, tell the server every 30s
  // that this window still has the chat open. The server treats a window as gone after 90s
  // without one (ItemRequestPresenceChannel::STALE_AFTER), and only emails the other party about
  // a new message when none of their windows is present.
  const startHeartbeat = () => {
    if (heartbeatIntervalRef.current) {
      return;
    }

    heartbeatIntervalRef.current = setInterval(() => {
      if (presenceSubscriptionRef.current) {
        try {
          presenceSubscriptionRef.current.perform('heartbeat');
        } catch (err) {
          console.warn('Failed to send presence heartbeat:', err);
        }
      }
    }, 30000);
  };

  const stopHeartbeat = () => {
    if (heartbeatIntervalRef.current) {
      clearInterval(heartbeatIntervalRef.current);
      heartbeatIntervalRef.current = null;
    }
  };

  const handleTyping = () => {
    // Clear existing timeout
    if (typingTimeoutRef.current) {
      clearTimeout(typingTimeoutRef.current);
    }

    // Send typing event after 300ms debounce
    typingTimeoutRef.current = setTimeout(() => {
      if (chatSubscriptionRef.current && isSubscribed) {
        try {
          chatSubscriptionRef.current.send({
            action: 'typing',
            is_typing: true
          });
        } catch (err) {
          console.warn('Failed to send typing event:', err);
        }
      }
    }, 300);
  };

  const handleStopTyping = () => {
    // Clear typing timeout
    if (typingTimeoutRef.current) {
      clearTimeout(typingTimeoutRef.current);
      typingTimeoutRef.current = null;
    }

    // Send stop typing event
    if (chatSubscriptionRef.current && isSubscribed) {
      try {
        chatSubscriptionRef.current.send({
          action: 'typing',
          is_typing: false
        });
      } catch (err) {
        console.warn('Failed to send stop typing event:', err);
      }
    }
  };

  const handleSendMessage = async () => {
    const trimmedMessage = newMessage.trim();
    if (!writable || !trimmedMessage || trimmedMessage.length > 1000 || sending) {
      return;
    }

    try {
      setSending(true);
      setError(null);

      // Stop typing indicator before sending
      handleStopTyping();

      // Send message via ActionCable
      chatSubscriptionRef.current?.send({
        content: trimmedMessage
      });

      // Clear input
      setNewMessage('');
    } catch (err) {
      console.error('Error sending message:', err);
      setError('Failed to send message. Please try again.');
    } finally {
      setSending(false);
    }
  };

  const handleKeyPress = (e) => {
    if (e.key === 'Enter' && !e.shiftKey) {
      e.preventDefault();
      handleSendMessage();
    }
  };

  const isOtherUserActive = () => {
    return otherUser && activeUsers.includes(otherUser.id);
  };

  const remainingChars = 1000 - newMessage.length;

  if (loading) {
    return (
      <div className="mt-6 p-4 bg-white rounded-lg shadow-md">
        <p className="text-sm text-gray-500">Loading chat...</p>
      </div>
    );
  }

  return (
    <div className="mt-6 bg-white rounded-lg shadow-md">
      <div className="p-4 border-b border-gray-200">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-2">
            <h3 className="text-lg font-semibold text-gray-900">Messages</h3>
            {otherUser && (
            <div className="flex items-center gap-1">
              <div
                className={`w-3 h-3 rounded-full ${
                  isOtherUserActive() ? 'bg-green-500' : 'bg-gray-400'
                }`}
                title={isOtherUserActive() ? 'Active' : 'Inactive'}
              />
              <span className="text-xs text-gray-500">
                {isOtherUserActive() ? 'Active' : 'Inactive'}
              </span>
            </div>
            )}
          </div>
        </div>
      </div>

      {error && (
        <div className="p-3 mx-4 mt-4 bg-red-50 border border-red-200 rounded text-red-700 text-sm">
          {error}
        </div>
      )}

      {/* Chat History */}
      <div className="p-4 h-96 overflow-y-auto bg-gray-50">
        {messages.length === 0 ? (
          <p className="text-sm text-gray-500 text-center py-8">
            No messages yet. Start the conversation!
          </p>
        ) : (
          <div className="space-y-4">
            {messages.map((message) => {
              const isOwnMessage = message.user_id === currentUser?.id;
              if (message.event) {
                return (
                  <div key={message.id} className="text-center px-2">
                    <p className="text-sm italic text-gray-600">
                      <span className="text-gray-400">{formatEventTime(message.created_at)} · </span>
                      {describeRequestEvent(message, currentUser?.id)}
                    </p>
                    {eventNote(message) && (
                      <p className="mt-1 text-sm italic text-gray-500 whitespace-pre-wrap break-words">
                        &ldquo;{linkifyText(eventNote(message))}&rdquo;
                      </p>
                    )}
                  </div>
                );
              }
              return (
                <div
                  key={message.id}
                  className={`flex ${isOwnMessage ? 'justify-end' : 'justify-start'}`}
                >
                  <div
                    className={`max-w-xs lg:max-w-md px-4 py-2 rounded-lg ${
                      isOwnMessage
                        ? 'bg-emerald-600 text-white'
                        : 'bg-white text-gray-900 border border-gray-200'
                    }`}
                  >
                    <div className="text-xs font-medium mb-1 opacity-75">
                      {isOwnMessage
                        ? 'You'
                        : `${message.user_name}${ROLE_LABELS[message.user_role] ? ` (${ROLE_LABELS[message.user_role]})` : ''}`}
                    </div>
                    <div className="text-sm whitespace-pre-wrap break-words">
                      {linkifyText(message.content)}
                    </div>
                    <div className="text-xs mt-1 opacity-75">
                      {new Date(message.created_at).toLocaleTimeString([], {
                        hour: '2-digit',
                        minute: '2-digit'
                      })}
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        )}
        <div ref={messagesEndRef} />
      </div>

      {/* Typing Indicator */}
      {isOtherUserTyping && otherUser && (
        <div className="px-4 py-2 border-t border-gray-200 bg-gray-50">
          <p className="text-sm italic text-gray-500">
            {otherUser.name} is typing...
          </p>
        </div>
      )}

      {/* Message Input, or why the thread is read-only */}
      {!writable ? (
        <div className="p-4 border-t border-gray-200 bg-gray-50 text-sm text-gray-600">
          {closedNotice || 'This conversation is read-only.'}
        </div>
      ) : (
      <div className="p-4 border-t border-gray-200">
        <div className="flex gap-2">
          <textarea
            value={newMessage}
            onChange={(e) => {
              setNewMessage(e.target.value);
              if (e.target.value.trim()) {
                handleTyping();
              } else {
                handleStopTyping();
              }
            }}
            onBlur={handleStopTyping}
            onKeyPress={handleKeyPress}
            placeholder="Type your message..."
            rows={3}
            maxLength={1000}
            className="flex-1 px-3 py-2 border border-gray-300 rounded-md focus:outline-none focus:ring-2 focus:ring-emerald-500 focus:border-transparent resize-none"
            disabled={sending || !isSubscribed}
          />
          <div className="flex flex-col gap-2">
            <button
              onClick={handleSendMessage}
              disabled={!newMessage.trim() || newMessage.length > 1000 || sending || !isSubscribed}
              className="px-4 py-2 bg-emerald-600 text-white rounded-md hover:bg-emerald-700 disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
            >
              {sending ? 'Sending...' : 'Send'}
            </button>
          </div>
        </div>
        <div className="mt-2 flex justify-between items-center text-xs text-gray-500">
          <span>
            {remainingChars >= 0 ? `${remainingChars} characters remaining` : 'Message too long'}
          </span>
          {!isSubscribed && (
            <span className="text-amber-600">Connecting to chat...</span>
          )}
        </div>
        <p className="mt-2 text-xs text-gray-500">This request is active.</p>
      </div>
      )}
    </div>
  );
};

export default ChatSection;

