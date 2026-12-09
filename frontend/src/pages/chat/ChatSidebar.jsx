import { useEffect, useRef, useState } from 'react';
import api from '../../api/api';
import ChatMediaPreview from './ChatMediaPreview';
import MessageStatus from './MessageStatus';
import ChatSearchResult from './ChatSearchResult';
import CreateGroupPanel from './CreateGroupPanel';
import NewMessagePanel from './NewMessagePanel';
import { getFileUrl } from '../../api/fileUrl';
import { createConversationApi } from '../../api/messagesApi';
import { getIdentityColors } from '../../utils/identityColors';
import { getReplyMessagePreview } from '../../utils/replyMessage';
import { t } from '../../utils/i18n';
import { IoArrowBack, IoArrowRedoOutline, IoBookmarkOutline, IoCallOutline, IoChatbubbleEllipses, IoVideocamOutline, IoMusicalNotesOutline, IoMicOutline, IoDocumentOutline } from 'react-icons/io5';

const CHAT_PAGE_SIZE = 24;
const chatTimeFormatter = new Intl.DateTimeFormat(undefined, { hour: '2-digit', minute: '2-digit' });

function formatChatTime(timestamp) {
  const time = Date.parse(timestamp);
  return Number.isFinite(time) ? chatTimeFormatter.format(time) : '';
}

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
  onBack,
  setShowGroupInfo,
  setGroupInfo,
  language,
  refreshConversations,
  onSearchResult,
}) {
  const [showCreateGroup, setShowCreateGroup] = useState(false);
  const [showNewMessage, setShowNewMessage] = useState(false);
  const [query, setQuery] = useState('');
  const queryRef = useRef(query);
  queryRef.current = query;
  const [results, setResults] = useState([]);
  const [searchState, setSearchState] = useState('');
  const [searchOffset, setSearchOffset] = useState(0);
  const [hasMoreSearch, setHasMoreSearch] = useState(false);
  const [visibleChatCount, setVisibleChatCount] = useState(CHAT_PAGE_SIZE);
  const listRef = useRef(null);
  const moreChatsRef = useRef(null);
  const showMoreChats = !query.trim() && visibleChatCount < conversations.length;

  useEffect(() => {
    if (!showMoreChats || !listRef.current || !moreChatsRef.current) return;
    const observer = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) {
        observer.disconnect();
        setVisibleChatCount((count) => count + CHAT_PAGE_SIZE);
      }
    }, { root: listRef.current, rootMargin: '160px' });
    observer.observe(moreChatsRef.current);
    return () => observer.disconnect();
  }, [showMoreChats, visibleChatCount, showCreateGroup, showNewMessage]);
  useEffect(() => {
    let active = true;
    setResults([]);
    setSearchOffset(0);
    setHasMoreSearch(false);
    if (!query.trim()) { setSearchState(''); return; }
    setSearchState('loading');
    const timer = setTimeout(() => {
      api.get('/messages/search', { params: { q: query.trim(), limit: 20, offset: 0 } }).then(({ data }) => {
        if (!active) return;
        setResults(data);
        setSearchOffset(data.length);
        setHasMoreSearch(data.length === 20);
        setSearchState('');
      }).catch(() => active && setSearchState('error'));
    }, 320);
    return () => { active = false; clearTimeout(timer); };
  }, [query]);
  const currentUser = JSON.parse(localStorage.getItem('user') || '{}');

  const handleGroupCreated = async () => {
    setShowCreateGroup(false);
    setShowNewMessage(false);
    await refreshConversations();
  };

  const handleSelectFriend = async (friend) => {
    const existing = conversations.find((item) => String(item.user_id) === String(friend.id));
    if (existing) {
      setShowNewMessage(false);
      await openConversation(existing);
      return;
    }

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
    if (String(selectedConv?.id) === String(conversation.id)) return;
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
      <div className="chat-sidebar-content">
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

        <div className="chat-list-search-wrap">
          <input className="chat-list-search" value={query} onChange={(event) => setQuery(event.target.value)} placeholder={t('search', language)} />
          {query && <button type="button" className="chat-search-clear" aria-label={language === 'uk' ? 'Скасувати пошук' : 'Clear search'} onClick={() => setQuery('')}>×</button>}
        </div>
        <div ref={listRef} className="chat-sidebar-list custom-scroll">
        {query.trim() && <div className="chat-search-results">
          {searchState === 'loading' && <p>{t('loading', language)}</p>}
          {searchState === 'error' && <p>{language === 'uk' ? 'Не вдалося виконати пошук' : 'Search failed'}</p>}
          {!searchState && results.length === 0 && <p>{language === 'uk' ? 'Нічого не знайдено' : 'No results'}</p>}
          <div className="chat-search-results-heading">{language === 'uk' ? 'Повідомлення' : language === 'ru' ? 'Сообщения' : 'Messages'}</div>
          {results.map((result) => <ChatSearchResult key={result.messageId} result={result} query={query} language={language} onClick={() => onSearchResult(result)} />)}
          {hasMoreSearch && <button disabled={searchState === 'more'} onClick={async () => {
            const currentQuery = query;
            setSearchState('more');
            try {
              const { data } = await api.get('/messages/search', { params: { q: currentQuery.trim(), limit: 20, offset: searchOffset } });
              if (queryRef.current !== currentQuery) return;
              setResults((previous) => [...previous, ...data]);
              setSearchOffset((previous) => previous + data.length);
              setHasMoreSearch(data.length === 20);
              setSearchState('');
            } catch { if (queryRef.current === currentQuery) setSearchState('error'); }
          }}>{language === 'uk' ? 'Показати ще' : 'Show more'}</button>}
        </div>}
        {!query.trim() && conversations.length === 0 && (
          <p className="username">No conversations yet</p>
        )}

        {!query.trim() && conversations.slice(0, visibleChatCount).map((c) => {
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
                  loading="lazy"
                  decoding="async"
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
                  {c.last_message_created_at && <small className="chat-last-time">{formatChatTime(c.last_message_created_at)}</small>}
                  {String(c.last_message_sender_id) === String(currentUser.id) && <MessageStatus status={c.last_message_status} />}
                  {Number(c.mention_unread_count) > 0 && (
                    <span className="mention-badge">@</span>
                  )}
                  {Number(c.unread_count) > 0 && (
                    <span className="unread-badge">{c.unread_count}</span>
                  )}
                </span>
              </div>

              <div className="chat-preview-line"><ChatMediaPreview conversation={c} />
              {c.last_message_audio && <IoMicOutline />}
              {c.last_message_file && (c.last_message_file_mime?.startsWith('audio/') ? <IoMusicalNotesOutline /> : <IoDocumentOutline />)}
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

                return <div className="chat-preview">{getReplyMessagePreview(c.last_message_text)}</div>;
              })()}
              {!reactionText && !c.last_message_text && <div className="chat-preview">{c.message_request ? t('message_request', language) : c.last_message_file_name || (c.last_message_audio ? t('audio', language) : c.last_message_video ? t('video', language) : c.last_message_image ? (/\.gif(?:\?|$)/i.test(c.last_message_image) ? 'GIF' : t('photo', language)) : '')}</div>}
              </div>
            </div>

            </div>
          );
        })}
        {showMoreChats && <div ref={moreChatsRef} className="chat-list-load-more">
          <button type="button" className="secondary-btn" onClick={() => setVisibleChatCount((count) => count + CHAT_PAGE_SIZE)}>
            {t('chats_load_more', language)}
          </button>
        </div>}
        </div>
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
