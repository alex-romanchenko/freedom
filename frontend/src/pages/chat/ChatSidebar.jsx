import { useState } from 'react';
import CreateGroupPanel from './CreateGroupPanel';
import NewMessagePanel from './NewMessagePanel';
import { getFileUrl } from '../../api/fileUrl';
import { createConversationApi } from '../../api/messagesApi';
import { getIdentityColors } from '../../utils/identityColors';
import { t } from '../../utils/i18n';
import { IoArrowBack, IoArrowRedoOutline, IoBookmarkOutline, IoCallOutline, IoChatbubbleEllipses, IoVideocamOutline } from 'react-icons/io5';

function parseCallEvent(text = '') {
  if (!text.startsWith('CALL_EVENT|')) return null;

  const parts = text.split('|');
  if (parts.length < 6) return null;

  const callerId = Number(parts[2]);
  const receiverId = Number(parts[3]);

  if (!Number.isFinite(callerId) || !Number.isFinite(receiverId)) return null;

  return {
    status: parts[1],
    callerId,
    receiverId,
    durationSeconds: Number(parts[4]) || 0,
    isVideo: parts[5] === 'video',
  };
}

function parseForwardedPreview(text = '') {
  if (!text.startsWith('FORWARDED|')) return null;
  const parts = text.split('|');
  return parts.length > 2 ? parts.slice(2).join('|').trim() : '';
}

function currentLanguage() {
  try {
    const user = JSON.parse(localStorage.getItem('user') || '{}');
    return user.language || 'en';
  } catch {
    return 'en';
  }
}

function reactionPreviewText(preview) {
  const actor = preview?.actor_name;
  const reaction = preview?.reaction;
  if (!actor || !reaction) return '';
  switch (currentLanguage()) {
    case 'uk':
      return `${actor} відреагував(ла) ${reaction} на ваше повідомлення`;
    case 'ru':
      return `${actor} поставил(а) ${reaction} на ваше сообщение`;
    default:
      return `${actor} reacted ${reaction} to your message`;
  }
}

function callWord(key) {
  const language = currentLanguage();
  const words = {
    en: {
      incoming: 'Incoming call',
      outgoing: 'Outgoing call',
      missed: 'Missed call',
      canceled: 'Canceled call',
    },
    uk: {
      incoming: 'Вхідний виклик',
      outgoing: 'Вихідний виклик',
      missed: 'Пропущений виклик',
      canceled: 'Скасований виклик',
    },
    ru: {
      incoming: 'Входящий вызов',
      outgoing: 'Исходящий вызов',
      missed: 'Пропущенный вызов',
      canceled: 'Отмененный вызов',
    },
  };

  return words[language]?.[key] || words.en[key];
}

function formatCallDuration(seconds) {
  const value = Number(seconds) || 0;
  if (value <= 0) return '';

  const minutes = Math.floor(value / 60);
  const restSeconds = value % 60;

  return `${minutes}:${String(restSeconds).padStart(2, '0')}`;
}

function callPreviewText(event, currentUserId) {
  const isOutgoing = String(event.callerId) === String(currentUserId);
  const isMissedLike = ['missed', 'rejected', 'canceled'].includes(
    event.status
  );

  let title;
  if (isMissedLike) {
    title = isOutgoing ? callWord('canceled') : callWord('missed');
  } else {
    title = isOutgoing ? callWord('outgoing') : callWord('incoming');
  }

  const duration = formatCallDuration(event.durationSeconds);
  return duration ? `${title} (${duration})` : title;
}

function ChatSidebar({
  conversations,
  selectedConv,
  onlineUsers,
  setSelectedUserId,
  setSelectedConv,
  setTypingUserId,
  setMessageMenu,
  loadMessages,
  setDeleteDialogId,
  onBack,
  setShowGroupInfo,
  setGroupInfo,
  language,
  refreshConversations,
}) {
  const [showCreateGroup, setShowCreateGroup] = useState(false);
  const [showNewMessage, setShowNewMessage] = useState(false);
  const currentUser = JSON.parse(localStorage.getItem('user') || '{}');

  const handleGroupCreated = async () => {
    setShowCreateGroup(false);
    setShowNewMessage(false);
    await refreshConversations();
  };

  const handleSelectFriend = async (friend) => {
    const result = await createConversationApi(friend.id);
    const conversation = {
      ...result.conversation,
      user_id: friend.id,
      username: friend.username,
      display_name: friend.display_name || friend.username,
      avatar: friend.avatar,
      last_seen: friend.last_seen,
    };

    setSelectedUserId?.(friend.id);
    setSelectedConv(conversation);
    setTypingUserId(null);
    setMessageMenu(null);
    setShowGroupInfo(false);
    setGroupInfo(null);
    await loadMessages(conversation.id, conversation);
    setShowNewMessage(false);
    await refreshConversations();
  };

  const openConversation = async (conversation) => {
    setSelectedUserId?.(null);
    setSelectedConv(conversation);
    setTypingUserId(null);
    setMessageMenu(null);
    setShowGroupInfo(false);
    setGroupInfo(null);
    await loadMessages(conversation.id, conversation);
  };

  const handleOpenSavedMessages = async () => {
    let conversation = conversations.find(
      (item) => item.type === 'saved' || item.is_saved === true
    );

    if (!conversation) {
      const currentUserId = Number(currentUser.id);
      if (!currentUserId) return;
      const result = await createConversationApi(currentUserId);
      conversation = {
        ...result.conversation,
        user_id: currentUserId,
        type: 'saved',
      };
      await refreshConversations();
    }

    await openConversation(conversation);
  };

  if (showCreateGroup) {
    return (
      <div className="chat-sidebar">
        <CreateGroupPanel
          onClose={() => setShowCreateGroup(false)}
          onGroupCreated={handleGroupCreated}
        />
      </div>
    );
  }

  if (showNewMessage) {
    return (
      <div className="chat-sidebar">
        <NewMessagePanel
          language={language}
          onlineUsers={onlineUsers}
          onBack={() => setShowNewMessage(false)}
          onCreateGroup={() => setShowCreateGroup(true)}
          onSelectFriend={handleSelectFriend}
        />
      </div>
    );
  }

  return (
    <div className="chat-sidebar">
      <div className="chat-sidebar-content custom-scroll">
        <div className="chat-sidebar-header">
          <button className="mobile-chat-list-back-btn" onClick={onBack}>
            <IoArrowBack />
          </button>

          <div className="chat-sidebar-title-row">
            <h3>Chats</h3>

            <button
              className="saved-messages-open-btn"
              onClick={handleOpenSavedMessages}
              title={t('saved_messages', language)}
              aria-label={t('saved_messages', language)}
            >
              <IoBookmarkOutline />
            </button>

            <button
              className="create-group-open-btn"
              onClick={() => setShowCreateGroup(true)}
            >
              +
            </button>
          </div>
        </div>

        {conversations.length === 0 && (
          <p className="username">No conversations yet</p>
        )}

        {conversations.map((c) => {
          const isSaved = c.type === 'saved' || c.is_saved === true;
          const displayName = isSaved
            ? t('saved_messages', language)
            : c.display_name;
          const identityColors = getIdentityColors(
            c.username || c.user_id || c.id || displayName
          );
          const reactionText = reactionPreviewText(c.reaction_preview);

          return (
            <div
            key={c.id}
            onClick={async () => {
              await openConversation(c);
            }}
            className={`chat-item ${selectedConv?.id === c.id ? 'active' : ''}`}
          >
            <div
              className={`chat-avatar-wrap ${
                !isSaved && onlineUsers.includes(String(c.user_id)) ? 'online' : ''
              }`}
            >
              {isSaved ? (
                <div className="chat-avatar-placeholder saved-messages-avatar">
                  <IoBookmarkOutline />
                </div>
              ) : c.avatar ? (
                <img
                  className="chat-avatar"
                  src={getFileUrl(c.avatar)}
                  alt=""
                />
              ) : (
                <div
                  className="chat-avatar-placeholder"
                  style={{
                    backgroundColor: identityColors.background,
                    color: identityColors.foreground,
                  }}
                >
                  {displayName?.[0] || '?'}
                </div>
              )}
            </div>

            <div className="chat-item-content">
              <div className="chat-item-top">
                <div className="chat-list-name-row">
                  <strong>{displayName}</strong>

                  {!isSaved && onlineUsers.includes(String(c.user_id)) && (
                    <span className="chat-list-online-dot"></span>
                  )}
                </div>

                <span className="chat-badge-stack">
                  {Number(c.mention_unread_count) > 0 && (
                    <span className="mention-badge">@</span>
                  )}
                  {Number(c.unread_count) > 0 && (
                    <span className="unread-badge">{c.unread_count}</span>
                  )}
                </span>
              </div>

              {reactionText ? (
                <div className="chat-preview reaction-preview">{reactionText}</div>
              ) : c.last_message_text && (() => {
                const forwardedPreview = parseForwardedPreview(c.last_message_text);
                const callEvent = parseCallEvent(c.last_message_text);

                if (forwardedPreview !== null) {
                  return <div className="chat-preview forwarded-preview"><IoArrowRedoOutline /><span>{forwardedPreview}</span></div>;
                }

                if (callEvent) {
                  return (
                    <div className="chat-preview call-preview">
                      {callEvent.isVideo ? (
                        <IoVideocamOutline />
                      ) : (
                        <IoCallOutline />
                      )}
                      <span>{callPreviewText(callEvent, currentUser?.id)}</span>
                    </div>
                  );
                }

                return <div className="chat-preview">{c.last_message_text}</div>;
              })()}
            </div>

            {!c.is_group && !c.group_name && !c.group_id && c.type !== 'group' && (
              <button
                className="delete-dialog-btn"
                onClick={(e) => {
                  e.stopPropagation();
                  setDeleteDialogId(c.id);
                }}
              >
                ×
              </button>
            )}
            </div>
          );
        })}
      </div>

      <button
        type="button"
        className="new-message-fab"
        onClick={() => setShowNewMessage(true)}
        aria-label="New message"
      >
        <IoChatbubbleEllipses />
      </button>
    </div>
  );
}

export default ChatSidebar;
