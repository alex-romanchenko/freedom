import MessageBubble from './chat/MessageBubble';
import FloatingChatDate from './chat/FloatingChatDate';
import { formatChatDate, messageDayKey } from '../utils/chatDates';
import { createPortal } from 'react-dom';
import ChatHeader from './chat/ChatHeader';
import { countUnreadBelow, initialUnreadMessages } from '../utils/chatUnread';
import { fetchChatHistory } from '../utils/chatHistory';
import MessageRequestPanel from './chat/MessageRequestPanel';
import MediaPreviewModal from './chat/MediaPreviewModal';
import ChatInput from './chat/ChatInput';
import ForwardModal from './chat/ForwardModal';
import MessageContextMenu from './chat/MessageContextMenu';
import ChatSidebar from './chat/ChatSidebar';
import { useEffect, useEffectEvent, useLayoutEffect, useRef, useState } from 'react';
import api from '../api/api';
import socket from '../socket';
import { deleteConversationApi } from '../api/messagesApi';
import GroupInfoPanel from './chat/GroupInfoPanel';
import ContactInfoPanel from './chat/ContactInfoPanel';
import { GifSearchPanel } from './chat/GifPicker';
import { rememberGif } from './chat/gifRecents';
import { getFileUrl } from '../api/fileUrl';
import { t } from '../utils/i18n';
import {
  IoMic,
  IoMicOff,
  IoVideocam,
  IoVideocamOff,
  IoExpand,
  IoCall,
  IoCameraReverseOutline,
  IoArrowDown,
} from 'react-icons/io5';

function Chat({
  language,
  onUnreadCountChange,
  selectedUserId,
  setSelectedUserId,
  selectedConversationId,
  setSelectedConversationId,
  onOpenUser,
  audioCall,
  onBackToHome,
}) {
  const [conversations, setConversations] = useState([]);
  const composerOverlayRef = useRef(null);
  const [showScrollButton, setShowScrollButton] = useState(false);
  const [unreadBoundaryId, setUnreadBoundaryId] = useState(null);
  const [unreadMessageIds, setUnreadMessageIds] = useState([]);
  const hasUnreadMessages = unreadMessageIds.length > 0;
  const [unreadRemaining, setUnreadRemaining] = useState(0);
  const [selectedConv, setSelectedConv] = useState(null);
  const [requestGate, setRequestGate] = useState(null);
  const messageLoadRef = useRef(0);
  const historyAbortRef = useRef(null);
  const [requestBusy, setRequestBusy] = useState(false);
  const [requestError, setRequestError] = useState(false);
  const requestPending = selectedConv && (
    requestGate?.id === String(selectedConv.id) ? requestGate.pending : selectedConv.message_request === true
  );
  const requestChecking = selectedConv && requestGate?.id === String(selectedConv.id) && requestGate.checking;
  const requestLoadFailed = selectedConv && requestGate?.id === String(selectedConv.id) && requestGate.failed;
  const [isFakeFullscreen, setIsFakeFullscreen] = useState(false);
  const [messages, setMessages] = useState([]);
  const [highlightedMessageId, setHighlightedMessageId] = useState(null);
  const [messageMenu, setMessageMenu] = useState(null);
  const [showChatEmoji, setShowChatEmoji] = useState(false);
  const [hasMoreMessages, setHasMoreMessages] = useState(true);
  const loadingOlderRef = useRef(null);
  const olderScrollAnchorRef = useRef(null);
  const [openedImage, setOpenedImage] = useState(null);
  const [openedVideo, setOpenedVideo] = useState(null);
  const [deleteDialogId, setDeleteDialogId] = useState(null);
  const [groupInfo, setGroupInfo] = useState(null);
  const [showGroupInfo, setShowGroupInfo] = useState(false);
  const [showContactInfo, setShowContactInfo] = useState(false);
  const [gifSearchConversationId, setGifSearchConversationId] = useState(null);
  const showGifSearch = Boolean(
    selectedConv &&
    String(gifSearchConversationId) === String(selectedConv.id)
  );

useEffect(() => {
  if (
    selectedConv?.type === 'group'
  ) {
    setShowContactInfo(false);
  }
}, [selectedConv?.id, selectedConv?.type, selectedConv?.is_saved]);

useEffect(() => {
  if (selectedConv?.type !== 'group') return;
  api.get(`/group-chats/${selectedConv.id}`).then((res) => {
    setGroupInfo(res.data);
  }).catch(() => {});
}, [selectedConv?.id, selectedConv?.type]);

  const [typingUserId, setTypingUserId] = useState(null);
  const [typingUserName, setTypingUserName] = useState('');
  const typingTimeoutRef = useRef(null);

  const [onlineUsers, setOnlineUsers] = useState([]);
  const [lastSeenMap, setLastSeenMap] = useState({});

  const [chatFile, setChatFile] = useState(null);
  const [pendingPhotos, setPendingPhotos] = useState([]);
  useEffect(() => {
    if (chatFile?.type?.startsWith('image/')) {
      setPendingPhotos([chatFile]);
      setChatFile(null);
    }
  }, [chatFile]);
  const [isDraggingImage, setIsDraggingImage] = useState(false);
  const [text, setText] = useState('');
  const [replyTo, setReplyTo] = useState(null);
  const [editingMessage, setEditingMessage] = useState(null);
  const [forwardMessageData, setForwardMessageData] = useState(null);

  const messagesEndRef = useRef(null);
  const messagesContainerRef = useRef(null);
  const [replyReturnPosition, setReplyReturnPosition] = useState(null);
  const [searchTarget, setSearchTarget] = useState(null);
  const shouldScrollToBottomRef = useRef(false);
  const unreadPositionPendingRef = useRef(false);
  const unreadPositionCancelledRef = useRef(false);
  const unreadCompletedRef = useRef(true);
  const markingReadRef = useRef(new Map());
  const unreadMarkerRef = useRef(null);
  const unreadRowsRef = useRef(null);
  const scrollInputRef = useRef(0);
  const chatImageInputRef = useRef(null);
  const textareaRef = useRef(null);
  useEffect(() => {
    const composer = composerOverlayRef.current;
    const container = messagesContainerRef.current;
    if (!composer || !container) return;
    let previousHeight;
    const updateHeight = () => {
      const height = `${Math.ceil(composer.getBoundingClientRect().height) + 24}px`;
      if (height === previousHeight) return;
      previousHeight = height;
      const wasAtBottom = container.scrollHeight - container.scrollTop - container.clientHeight < 50;
      container.parentElement.style.setProperty('--composer-height', height);
      if (wasAtBottom) container.scrollTop = container.scrollHeight;
    };
    updateHeight();
    const observer = new ResizeObserver(updateHeight);
    observer.observe(composer);
    return () => observer.disconnect();
  }, [selectedConv?.id, requestChecking, requestPending, requestLoadFailed]);
  const chatEmojiRef = useRef(null);
  const joinedConversationRef = useRef(null);
  const videoCallBoxRef = useRef(null);

  const currentUser = JSON.parse(localStorage.getItem('user'));

  useEffect(() => {
    setReplyReturnPosition(null);
  }, [selectedConv?.id]);

const {
  isCalling,
  isInCall,
  isMuted,
  toggleMute,
  callStatus,
  callDuration,
  startCall,
  endCall,
  localVideoRef,
  remoteVideoRef,
  attachVideoStreams,
  isVideoCall,
  isCameraOff,
  toggleCamera,
  switchCamera,
} = audioCall;

useEffect(() => {
  const isCallScreenActive = Boolean(selectedConv && (isInCall || isCalling));

  document.body.classList.toggle('mobile-call-active', isCallScreenActive);

  return () => {
    document.body.classList.remove('mobile-call-active');
  };
}, [selectedConv, isInCall, isCalling]);

useEffect(() => {
  if (selectedConv) return;
  setUnreadBoundaryId(null);
  setUnreadMessageIds([]);
  setUnreadRemaining(0);
  unreadPositionPendingRef.current = false;
  unreadPositionCancelledRef.current = false;
  unreadCompletedRef.current = true;
}, [selectedConv]);

const scrollToBottom = () => {
  if (replyReturnPosition) {
    const container = messagesContainerRef.current;
    const source = container?.querySelector(`[data-message-id="${replyReturnPosition.messageId}"]`);
    if (container) {
      const top = source
        ? container.scrollTop + source.getBoundingClientRect().top - container.getBoundingClientRect().top - replyReturnPosition.offset
        : replyReturnPosition.scrollTop;
      container.scrollTo({ top, behavior: 'smooth' });
    }
    setReplyReturnPosition(null);
    return;
  }
  const container = messagesContainerRef.current;
  container?.scrollTo({ top: container.scrollHeight, behavior: 'smooth' });

  unreadPositionCancelledRef.current = true;
  unreadPositionPendingRef.current = false;
  if (container) updateUnreadProgress(container);
};

const handleGroupDeletedOrLeft = async () => {
  cancelMessageLoad();
  setSelectedConv(null);
  setMessages([]);
  setShowGroupInfo(false);
  setGroupInfo(null);

  await refreshConversations();
};

  const appendMessageOnce = (message) => {
    if (!message?.id) return;

    setMessages((prev) => {
      if (prev.some((item) => String(item.id) === String(message.id))) {
        return prev;
      }

      return [...prev, message];
    });
  };

  const compressChatImage = async (file) => {
    if (
      !file?.type?.startsWith('image/') ||
      file.type === 'image/gif' ||
      file.type === 'image/svg+xml' ||
      file.type === 'image/heic' ||
      file.type === 'image/heif' ||
      file.size < 700 * 1024
    ) {
      return file;
    }

    const imageUrl = URL.createObjectURL(file);

    try {
      const image = await new Promise((resolve, reject) => {
        const img = new Image();
        img.onload = () => resolve(img);
        img.onerror = reject;
        img.src = imageUrl;
      });

      const maxSide = 1600;
      const scale = Math.min(1, maxSide / Math.max(image.width, image.height));
      const width = Math.max(1, Math.round(image.width * scale));
      const height = Math.max(1, Math.round(image.height * scale));

      const canvas = document.createElement('canvas');
      canvas.width = width;
      canvas.height = height;

      const ctx = canvas.getContext('2d');
      if (!ctx) return file;

      ctx.drawImage(image, 0, 0, width, height);

      const blob = await new Promise((resolve) => {
        canvas.toBlob(resolve, 'image/jpeg', 0.78);
      });

      if (!blob || blob.size >= file.size) return file;

      const baseName = file.name.replace(/\.[^.]+$/, '');

      return new File([blob], `${baseName}.jpg`, {
        type: 'image/jpeg',
        lastModified: Date.now(),
      });
    } catch (error) {
      console.warn('Image compression skipped:', error);
      return file;
    } finally {
      URL.revokeObjectURL(imageUrl);
    }
  };

  const playMessageSound = () => {
    const audio = new Audio('/sounds/message.mp3');
    audio.volume = 0.4;
    audio.play().catch(() => {});
  };

  const openGroupInfo = async () => {
  if (selectedConv?.type !== 'group') return;

  const res = await api.get(`/group-chats/${selectedConv.id}`);

  setGroupInfo(res.data);
  setShowGroupInfo(true);
};
  const toggleFullscreen = () => {
  const el = videoCallBoxRef.current;

  if (!el) return;

  const isIPhone = /iPhone|iPod/.test(navigator.userAgent);

  if (isIPhone) {
    setIsFakeFullscreen((prev) => !prev);
    return;
  }

  if (!document.fullscreenElement) {
    el.requestFullscreen?.();
  } else {
    document.exitFullscreen?.();
  }
};

  const cancelMessageLoad = () => {
    messageLoadRef.current += 1;
    historyAbortRef.current?.abort();
  };

  const loadMessages = async (id, conversationOverride = null) => {
    const load = ++messageLoadRef.current;
    historyAbortRef.current?.abort();
    const controller = new AbortController();
    historyAbortRef.current = controller;
    const conversation =
      conversationOverride ||
      conversations.find((item) => String(item.id) === String(id)) ||
      (String(selectedConv?.id) === String(id) ? selectedConv : null);
    const privateChat = conversation?.type !== 'group' && conversation?.type !== 'saved' && !conversation?.is_saved;
    const knownPending = requestGate?.id === String(id)
      ? requestGate.pending === true
      : conversation?.message_request === true;
    setRequestGate({ id: String(id), pending: knownPending, checking: true });
    const unreadCount = Math.max(Number(conversation?.unread_count || 0), 0);
    const limit = Math.max(30, unreadCount + 1);
    let history;
    try {
      history = await fetchChatHistory(api, id, { limit, privateChat, knownPending, signal: controller.signal });
    } catch {
      if (!controller.signal.aborted && load === messageLoadRef.current) {
        setRequestGate({ id: String(id), pending: knownPending, failed: true });
      }
      return;
    }
    if (controller.signal.aborted || load !== messageLoadRef.current) return;
    setRequestGate({ id: String(id), pending: history.pending });
    if (history.pending) {
      setMessages([]);
      return;
    }
    const unreadItems = initialUnreadMessages(history.messages, currentUser?.id, unreadCount);

    shouldScrollToBottomRef.current = unreadItems.length === 0;
    unreadPositionPendingRef.current = unreadItems.length > 0;
    unreadPositionCancelledRef.current = false;
    unreadCompletedRef.current = unreadItems.length === 0;
    setUnreadMessageIds(unreadItems.map((message) => String(message.id)));
    setUnreadBoundaryId(unreadItems[0]?.id ?? null);
    setUnreadRemaining(unreadItems.length);
    setShowScrollButton(false);
    setMessages(history.messages);
    setHasMoreMessages(history.messages.length === limit);

    if (String(joinedConversationRef.current) !== String(id)) {
      socket.emit('joinConversation', id);
      joinedConversationRef.current = id;
    }
  };

  const loadOlderMessages = async () => {
    if (
      !selectedConv ||
      messages.length === 0 ||
      loadingOlderRef.current === messageLoadRef.current ||
      !hasMoreMessages
    ) {
      return;
    }

    const el = messagesContainerRef.current;
    if (!el) return;

    const oldestMessage = messages[0];
    const load = messageLoadRef.current;
    loadingOlderRef.current = load;
    const signal = historyAbortRef.current?.signal;
    try {
      const { data } = await api.get(`/messages/${selectedConv.id}`, {
        signal,
        params: { before: oldestMessage.created_at, limit: 30 },
      });
      if (signal?.aborted || load !== messageLoadRef.current) return;
      if (data.length < 30) setHasMoreMessages(false);
      if (!data.length) return;
      const anchor = el.querySelector(`[data-message-id="${oldestMessage.id}"]`);
      if (anchor) olderScrollAnchorRef.current = { anchor, top: anchor.getBoundingClientRect().top, load };
      setMessages((prev) => [...data, ...prev]);
    } catch (error) {
      if (!signal?.aborted) console.error('Failed to load older messages:', error);
    } finally {
      if (loadingOlderRef.current === load) loadingOlderRef.current = null;
    }
  };

  useLayoutEffect(() => {
    const previous = olderScrollAnchorRef.current;
    olderScrollAnchorRef.current = null;
    const container = messagesContainerRef.current;
    if (!previous || previous.load !== messageLoadRef.current || !container?.contains(previous.anchor)) return;
    container.scrollTop += previous.anchor.getBoundingClientRect().top - previous.top;
  }, [messages]);

  const refreshConversations = async ({ openFirst = false, signal } = {}) => {
    const load = messageLoadRef.current;
    const res = await api.get('/messages', { signal });
    if (signal?.aborted) return;
    setConversations(res.data);

    const totalUnread = res.data.reduce((sum, conv) => {
      return sum + Number(conv.unread_count || 0);
    }, 0);

    onUnreadCountChange(totalUnread);

    if (!openFirst || load !== messageLoadRef.current) return;

    const isCompactChat =
      window.innerWidth <= 768 ||
      (window.innerWidth <= 1024 && window.matchMedia('(orientation: portrait)').matches);

    const first = res.data.find((item) => !item.message_request);
    const hasRequestedChat = res.data.some((item) =>
      (selectedUserId && String(item.user_id) === String(selectedUserId)) ||
      (selectedConversationId && String(item.id) === String(selectedConversationId))
    );
    if (first && !isCompactChat && !hasRequestedChat) {
      setSelectedConv(first);
      await loadMessages(first.id, first);
    }
  };

  const handleRequestAction = async (action) => {
    if (!selectedConv || requestBusy) return;
    setRequestError(false);
    if (action === 'ignore') {
      cancelMessageLoad();
      setSelectedUserId?.(null);
      setSelectedConversationId?.(null);
      setSelectedConv(null);
      setMessages([]);
      return;
    }
    setRequestBusy(true);
    const load = messageLoadRef.current;
    try {
      await api.post(`/messages/${selectedConv.id}/request`, { action });
      if (load !== messageLoadRef.current) return;
      if (action === 'open') await loadMessages(selectedConv.id);
      else {
        cancelMessageLoad();
        setSelectedUserId?.(null);
        setSelectedConversationId?.(null);
        setSelectedConv(null);
        setMessages([]);
        void refreshConversations();
      }
    } catch (error) {
      if (load !== messageLoadRef.current) return;
      if (error.response?.status === 409) await loadMessages(selectedConv.id).catch(() => setRequestError(true));
      else setRequestError(true);
    } finally {
      setRequestBusy(false);
    }
  };

  const deleteConversation = async (conversationId) => {
    await deleteConversationApi(conversationId);

    if (selectedConv?.id === conversationId) {
      cancelMessageLoad();
      setSelectedConv(null);
      setMessages([]);
    }

    setDeleteDialogId(null);
    await refreshConversations();
  };

  const isUserAtBottom = () => {
    const el = messagesContainerRef.current;
    if (!el) return false;

    return el.scrollHeight - el.scrollTop <= el.clientHeight + 50;
  };

  const pinMessagesToBottom = (settle = false) => {
    const el = messagesContainerRef.current;
    const load = messageLoadRef.current;
    const input = scrollInputRef.current;
    const scroll = () => {
      if (el && messagesContainerRef.current === el && load === messageLoadRef.current && input === scrollInputRef.current) {
        el.scrollTop = el.scrollHeight;
      }
    };

    requestAnimationFrame(scroll);
    if (settle) window.setTimeout(scroll, 120);
  };

  const openMentionPrivateChat = async (username) => {
    if (!username || username.toLowerCase() === 'all') return;

    try {
      const profileResponse = await api.get(`/users/${encodeURIComponent(username)}`);
      const user = profileResponse.data?.user;
      if (!user?.id || String(user.id) === String(currentUser?.id)) return;

      const conversationResponse = await api.post(`/messages/conversations/${user.id}`);
      const conversation = conversationResponse.data?.conversation;
      if (!conversation?.id) return;

      const nextConversation = {
        ...conversation,
        user_id: user.id,
        username: user.username,
        display_name: user.displayName || user.display_name || user.username,
        avatar: user.avatar,
      };
      setShowGroupInfo(false);
      setShowContactInfo(false);
      setSelectedConv(nextConversation);
      await loadMessages(nextConversation.id, nextConversation);
      await refreshConversations();
    } catch (error) {
      console.error('Cannot open mentioned user chat', error);
    }
  };

  const markConversationRead = async (conversationId) => {
    if (!conversationId) return false;
    const key = String(conversationId);
    if (markingReadRef.current.has(key)) return markingReadRef.current.get(key);
    const request = (async () => {
      try {
        const { data } = await api.post(`/messages/${conversationId}/read`);
        if (data?.pending) return false;
      } catch (error) {
        console.error('Mark conversation read failed:', error);
        return false;
      }
      try {
        const { data } = await api.get('/messages');
        setConversations(data);
        onUnreadCountChange(data.reduce((sum, conv) => sum + Number(conv.unread_count || 0), 0));
      } catch (error) {
        console.error('Refresh read counts failed:', error);
      }
      return true;
    })().finally(() => markingReadRef.current.delete(key));
    markingReadRef.current.set(key, request);
    return request;
  };

  const updateUnreadProgress = (container) => {
    if (document.hidden || unreadCompletedRef.current || !container.clientHeight || !unreadMessageIds.length) return;
    const composer = composerOverlayRef.current;
    const bottom = container.getBoundingClientRect().bottom;
    const visibleBottom = composer ? Math.min(bottom, composer.getBoundingClientRect().top) : bottom;
    const atBottom = container.scrollHeight - container.scrollTop - container.clientHeight <= 2;
    let index = unreadRowsRef.current;
    if (index?.container !== container || index.messages !== messages || index.ids !== unreadMessageIds) {
      const ids = new Set(unreadMessageIds);
      const rows = Array.from(container.querySelectorAll(':scope > [data-message-id]'))
        .filter((row) => ids.has(row.dataset.messageId));
      index = { container, messages, ids: unreadMessageIds, rows, missingCount: ids.size - rows.length };
      unreadRowsRef.current = index;
    }
    const remaining = countUnreadBelow(index.rows, index.missingCount, visibleBottom, atBottom);
    setUnreadRemaining((previous) => Math.min(previous, remaining));
    if (remaining || !selectedConv) return;

    const load = messageLoadRef.current;
    const seenIds = new Set(unreadMessageIds);
    unreadCompletedRef.current = true;
    unreadPositionPendingRef.current = false;
    void markConversationRead(selectedConv.id).then((read) => {
      if (load !== messageLoadRef.current) return;
      if (read) {
        setUnreadMessageIds((ids) => ids.filter((id) => !seenIds.has(id)));
        setUnreadBoundaryId((id) => seenIds.has(String(id)) ? null : id);
      } else {
        unreadCompletedRef.current = false;
        setUnreadRemaining(unreadMessageIds.length);
      }
    });
  };

  const checkVisibleUnread = useEffectEvent((container) => updateUnreadProgress(container));
  const trackChatScroll = useEffectEvent((container, previousTop) => {
    const top = container.scrollTop;
    setShowScrollButton(container.scrollHeight - top - container.clientHeight > 250);
    if (!unreadPositionPendingRef.current && top < 40 && top < previousTop) {
      void loadOlderMessages();
    }
    return top;
  });

  const handleScrollInput = () => {
    scrollInputRef.current += 1;
    unreadPositionCancelledRef.current = true;
    unreadPositionPendingRef.current = false;
  };

  const parseForwardMessage = (messageText) => {
    if (!messageText?.startsWith('FORWARDED|')) return null;

    const parts = messageText.split('|');

    if (parts.length < 3) return null;

    return {
      name: parts[1],
      text: parts.slice(2).join('|'),
    };
  };


  const revealReplyTarget = async (reply, sourceMessage) => {
    shouldScrollToBottomRef.current = false;
    unreadPositionCancelledRef.current = true;
    unreadPositionPendingRef.current = false;
    const container = messagesContainerRef.current;
    const source = container?.querySelector(`[data-message-id="${sourceMessage?.id}"]`);
    const origin = container && sourceMessage ? {
      messageId: sourceMessage?.id,
      scrollTop: container.scrollTop,
      offset: source ? source.getBoundingClientRect().top - container.getBoundingClientRect().top : 0,
    } : null;
    let messageId = Number(reply?.messageId);
    let createdAtMs = Number(reply?.createdAtMs);

    try {
      if (!Number.isFinite(messageId) || messageId <= 0) {
        const preview = String(reply?.preview || '').trim();
        if (preview.length < 2 || !selectedConv) return;

        const response = await api.get(
          `/messages/search?q=${encodeURIComponent(preview)}&limit=50&offset=0`
        );
        const sourceId = Number(sourceMessage?.id);
        const sourceTime = new Date(sourceMessage?.created_at || 0).getTime();
        const matches = response.data
          .filter((result) => {
            const resultTime = new Date(result.createdAt).getTime();
            return (
              Number(result.messageId) !== sourceId &&
              String(result.conversationId) === String(selectedConv.id) &&
              (!Number.isFinite(sourceTime) || resultTime <= sourceTime) &&
              String(result.text || '').includes(preview) &&
              (!result.senderName || result.senderName === reply.name)
            );
          })
          .sort((left, right) => {
            const leftExact = String(left.text || '').trim() === preview;
            const rightExact = String(right.text || '').trim() === preview;
            if (leftExact !== rightExact) return leftExact ? -1 : 1;
            return (
              new Date(right.createdAt).getTime() -
              new Date(left.createdAt).getTime()
            );
          });
        const match = matches[0];
        if (!match) return;

        messageId = Number(match.messageId);
        createdAtMs = new Date(match.createdAt).getTime();
      }

      if (!messages.some((message) => Number(message.id) === messageId)) {
        if (!selectedConv || !Number.isFinite(createdAtMs)) return;

        const targetDate = new Date(createdAtMs);
        const [olderResponse, newerResponse] = await Promise.all([
          api.get(
            `/messages/${selectedConv.id}?before=${encodeURIComponent(
              new Date(createdAtMs + 1).toISOString()
            )}&limit=30`
          ),
          api.get(
            `/messages/${selectedConv.id}?after=${encodeURIComponent(
              targetDate.toISOString()
            )}&limit=30`
          ),
        ]);

        const seen = new Set();
        const targetMessages = [
          ...olderResponse.data,
          ...newerResponse.data,
          ...messages,
        ]
          .filter((message) => {
            const key = String(message.id);
            if (seen.has(key)) return false;
            seen.add(key);
            return true;
          })
          .sort(
            (left, right) =>
              new Date(left.created_at).getTime() -
              new Date(right.created_at).getTime()
          );
        setMessages(targetMessages);
        setHasMoreMessages(olderResponse.data.length === 30);
      }

      setReplyReturnPosition(origin);
      shouldScrollToBottomRef.current = false;
      setHighlightedMessageId(messageId);
      window.requestAnimationFrame(() => {
        window.requestAnimationFrame(() => {
          const list = messagesContainerRef.current;
          const target = list?.querySelector(`[data-message-id="${messageId}"]`);
          if (list && target) {
            const top = list.scrollTop + target.getBoundingClientRect().top -
              list.getBoundingClientRect().top - (list.clientHeight - target.offsetHeight) / 2;
            list.scrollTo({ top, behavior: 'smooth' });
          }
        });
      });

      window.setTimeout(() => {
        setHighlightedMessageId((current) =>
          Number(current) === messageId ? null : current
        );
      }, 3000);
    } catch (error) {
      console.error('Cannot reveal reply target:', error);
    }
  };

  useEffect(() => {
    if (!searchTarget || String(selectedConv?.id) !== String(searchTarget.conversationId)) return;
    setSearchTarget(null);
    revealReplyTarget({ messageId: searchTarget.messageId, createdAtMs: new Date(searchTarget.createdAt).getTime() }, null);
  }, [searchTarget, selectedConv?.id]);

  const openSearchResult = async (result) => {
    if (String(selectedConv?.id) === String(result.conversationId)) {
      await revealReplyTarget({
        messageId: result.messageId,
        createdAtMs: new Date(result.createdAt).getTime(),
      }, null);
      return;
    }
    const conversation = conversations.find((item) => String(item.id) === String(result.conversationId));
    if (!conversation) return;
    setSelectedConv(conversation);
    setSelectedUserId(null);
    setTypingUserId(null);
    setMessageMenu(null);
    setShowGroupInfo(false);
    setShowContactInfo(false);
    await loadMessages(conversation.id, conversation);
    shouldScrollToBottomRef.current = false;
    setSearchTarget(result);
  };

  const selectedUploadFile = chatFile;
  const composerText = text;
  const sendMessage = async (options = {}) => {
    const chatFile = options.file || selectedUploadFile;
    const text = options.caption ?? composerText;
    if ((!text.trim() && !chatFile) || !selectedConv) return;

    let finalText = text;

    if (replyTo) {
      const parsedReply = parseReplyMessage(replyTo.text);
      const cleanPreview = parsedReply ? parsedReply.text : replyTo.text;

      finalText = `Reply to ${replyTo.display_name}: ${cleanPreview.slice(
        0,
        80
      )} [[reply:${replyTo.id}:${new Date(replyTo.created_at).getTime()}]]\n${text}`;
    }

    const formData = new FormData();
    formData.append('text', finalText);
    if (options.batchId) formData.append('mediaBatchId', options.batchId);

    const isMediaFile =
      chatFile?.type?.startsWith('image/') ||
      chatFile?.type?.startsWith('video/');

    if (chatFile) {
      const uploadFile = chatFile.type?.startsWith('image/')
        ? await compressChatImage(chatFile)
        : chatFile;

      formData.append(isMediaFile ? 'image' : 'file', uploadFile);
    }

    shouldScrollToBottomRef.current = true;

    const messageUrl =
      selectedConv.type === 'group'
        ? isMediaFile
          ? `/messages/group/${selectedConv.id}`
          : `/messages/group-file/${selectedConv.id}`
        : isMediaFile
        ? `/messages/${selectedConv.user_id}`
        : `/messages/file/${selectedConv.user_id}`;

    const response = await api.post(messageUrl, formData);
    const sentMessage = response.data?.data;

    if (sentMessage) {
      appendMessageOnce(sentMessage);
    }

    socket.emit('stopTyping', {
      conversationId: selectedConv.id,
      userId: currentUser.id,
    });

    setText('');
    setReplyTo(null);
    setChatFile(null);

    if (chatImageInputRef.current) {
      chatImageInputRef.current.value = '';
    }

    if (textareaRef.current) {
      textareaRef.current.style.height = 'auto';
    }

    await refreshConversations();
  };

const sendAudioMessage = async (audioBlob, audioDuration) => {
  if (!selectedConv) return;

  shouldScrollToBottomRef.current = true;

  const formData = new FormData();

const extension = audioBlob.fileExtension || 'webm';

formData.append(
  'audio',
  audioBlob,
  `voice-message.${extension}`
);

  formData.append(
    'audioDuration',
    audioDuration
  );

  const url =
    selectedConv.type === 'group'
      ? `/messages/group-audio/${selectedConv.id}`
      : `/messages/audio/${selectedConv.user_id}`;

  const response = await api.post(url, formData);
  const sentMessage = response.data?.data;

  if (sentMessage) {
    appendMessageOnce(sentMessage);
  }

  await refreshConversations();
};

  const deleteMessage = async () => {
    const messageId = messageMenu.message.id;

    await api.delete(`/messages/message/${messageId}`);
    closeMessageMenu();

    setMessages((prev) => prev.filter((m) => m.id !== messageId));

    const res = await api.get('/messages');
    setConversations(res.data);

    const totalUnread = res.data.reduce((sum, conv) => {
      return sum + Number(conv.unread_count || 0);
    }, 0);

    onUnreadCountChange(totalUnread);
  };

  const startEditMessage = () => {
    setEditingMessage(messageMenu.message);
    setText(messageMenu.message.text);
    closeMessageMenu();

    setTimeout(() => {
      textareaRef.current?.focus();
    }, 0);
  };

  const saveEditedMessage = async () => {
    if (!editingMessage || !text.trim()) return;

    const res = await api.put(`/messages/message/${editingMessage.id}`, {
      text,
    });

    setMessages((prev) =>
      prev.map((m) =>
        m.id === editingMessage.id ? { ...m, text: res.data.text } : m
      )
    );

    setEditingMessage(null);
    setText('');

    const conversationsRes = await api.get('/messages');
    setConversations(conversationsRes.data);

    const totalUnread = conversationsRes.data.reduce((sum, conv) => {
      return sum + Number(conv.unread_count || 0);
    }, 0);

    onUnreadCountChange(totalUnread);
  };

  const beginReply = (message) => {
    if (!message) return;
    setReplyTo(message);
    closeMessageMenu();

    setTimeout(() => {
      textareaRef.current?.focus();
    }, 0);
  };

  const startReply = () => beginReply(messageMenu?.message);

  const forwardMessage = () => {
    setForwardMessageData(messageMenu.message);
    closeMessageMenu();
  };

  const openMessageMenu = (e, message, isMine) => {
    e.preventDefault();

    const viewportWidth = window.innerWidth;
    const viewportHeight = window.innerHeight;
    const menuWidth = 230;
    const estimatedMenuHeight = 360;
    const margin = 12;
    const maxX = Math.max(margin, viewportWidth - menuWidth - margin);
    const shouldOpenUp =
      e.clientY + estimatedMenuHeight > viewportHeight - margin &&
      e.clientY > estimatedMenuHeight / 2;
    const x = Math.min(Math.max(e.clientX, margin), maxX);
    const y = shouldOpenUp
      ? Math.min(Math.max(e.clientY, estimatedMenuHeight + margin), viewportHeight - margin)
      : Math.min(
          Math.max(e.clientY, margin),
          Math.max(margin, viewportHeight - estimatedMenuHeight - margin)
        );

    setMessageMenu({
      message,
      isMine,
      x,
      y,
      openUp: shouldOpenUp,
    });
  };

  const closeMessageMenu = () => {
    setMessageMenu(null);
  };

  const sendForwardMessage = async (conversation) => {
    if (!forwardMessageData) return;

    const isGroup =
      conversation.type === 'group' ||
      conversation.is_group === true ||
      Boolean(conversation.group_id || conversation.group_name);

    const response = await api.post('/messages/forward', {
      messageId: forwardMessageData.id,
      isGroup,
      ...(isGroup
        ? { conversationId: conversation.id }
        : { userId: conversation.user_id }),
    });

    const forwardedMessage = response.data?.data;

    setForwardMessageData(null);

    if (selectedConv?.id === conversation.id) {
      if (forwardedMessage) {
        appendMessageOnce(forwardedMessage);
      } else {
        await loadMessages(conversation.id, conversation);
      }
    }

    await refreshConversations();
  };

  const sendGif = async (gif) => {
    if (!selectedConv || !gif?.url) return;

    try {
      const download = await fetch(gif.url);
      if (!download.ok) throw new Error(`GIF download failed (${download.status})`);

      const blob = await download.blob();
      const gifFile = new File([blob], `giphy_${gif.id || Date.now()}.gif`, {
        type: 'image/gif',
      });
      const formData = new FormData();
      formData.append('text', '');
      formData.append('image', gifFile);

      const messageUrl = selectedConv.type === 'group'
        ? `/messages/group/${selectedConv.id}`
        : `/messages/${selectedConv.user_id}`;

      shouldScrollToBottomRef.current = true;
      const response = await api.post(messageUrl, formData);
      const sentMessage = response.data?.data;
      if (sentMessage) appendMessageOnce(sentMessage);

      rememberGif(gif);
      setShowChatEmoji(false);
      setGifSearchConversationId(null);
      await refreshConversations();
    } catch (error) {
      console.error('GIF send error:', error);
      alert(
        language === 'uk'
          ? 'Не вдалося надіслати GIF'
          : language === 'ru'
            ? 'Не удалось отправить GIF'
            : 'Could not send GIF'
      );
    }
  };

  const openGifSearch = () => {
    setShowGroupInfo(false);
    setShowContactInfo(false);
    setGifSearchConversationId(selectedConv?.id ?? null);
  };

  const copyMessageText = async () => {
    if (!messageMenu?.message?.text) return;

    await navigator.clipboard.writeText(messageMenu.message.text);
    closeMessageMenu();
  };

  const getMyReaction = (message) => {
    return message?.reactions?.find((item) => item.reacted_by_me)?.reaction || null;
  };

  const setMessageReaction = (message, reaction) => {
    if (!selectedConv || !message) return;

    const nextReaction = getMyReaction(message) === reaction ? null : reaction;

    socket.emit('messageReaction', {
      conversationId: selectedConv.id,
      messageId: message.id,
      reaction: nextReaction,
    });

    closeMessageMenu();
  };

  const applyMessageReactionUpdate = ({
    conversationId,
    messageId,
    userId,
    reaction,
    reactions,
  }) => {
    if (String(conversationId) !== String(selectedConv?.id)) return;

    setMessages((prev) =>
      prev.map((message) => {
        if (String(message.id) !== String(messageId)) return message;

        const previousMyReaction = getMyReaction(message);
        const nextMyReaction =
          String(userId) === String(currentUser?.id) ? reaction : previousMyReaction;

        return {
          ...message,
          reactions: (reactions || []).map((item) => ({
            ...item,
            reacted_by_me: item.reaction === nextMyReaction,
          })),
        };
      })
    );
  };

  const handleDragOver = (e) => {
  e.preventDefault();
  setIsDraggingImage(true);
};

const handleDragLeave = (e) => {
  e.preventDefault();
  setIsDraggingImage(false);
};

const handleDropFile = (e) => {
  e.preventDefault();
  setIsDraggingImage(false);

  const file = e.dataTransfer.files?.[0];
  if (!file) return;

  setChatFile(file);
};

const formatCallDuration = (seconds = 0) => {
  const minutes = Math.floor(seconds / 60);
  const restSeconds = seconds % 60;

  return `${String(minutes).padStart(2, '0')}:${String(restSeconds).padStart(2, '0')}`;
};

const renderCallAvatar = (className) => {
  if (selectedConv?.avatar) {
    return (
      <img
        className={className}
        src={getFileUrl(selectedConv.avatar)}
        alt=""
      />
    );
  }

  return (
<div className={`${className} mobile-call-avatar-placeholder`} style={getIdentityAvatarStyle(selectedConv?.username || selectedConv?.user_id || selectedConv?.id)}>
      {selectedConv?.display_name?.[0] || '?'}
    </div>
  );
};

  const handlePasteImage = (e) => {
  const items = e.clipboardData?.items;
  if (!items) return;

  for (const item of items) {
    if (item.type.startsWith('image/')) {
      const file = item.getAsFile();
      if (file) {
        setChatFile(file);
      }
    }
  }
};

  const handleTextChange = (e) => {
    const keepPinnedToBottom = isUserAtBottom();
    setText(e.target.value);

    e.target.style.height = 'auto';
    e.target.style.height = e.target.scrollHeight + 'px';

    if (keepPinnedToBottom) pinMessagesToBottom();

    if (!selectedConv?.id || !currentUser?.id) return;

    socket.emit('typing', {
      conversationId: selectedConv.id,
      userId: currentUser.id,
      displayName: currentUser.display_name || currentUser.username || '',
    });

    clearTimeout(typingTimeoutRef.current);

    typingTimeoutRef.current = setTimeout(() => {
      socket.emit('stopTyping', {
        conversationId: selectedConv.id,
        userId: currentUser.id,
      });
    }, 1200);
  };

  const formatLastSeen = (dateString) => {
    if (!dateString) return '';

      
    const date = new Date(dateString);
    const diffMs = Date.now() - date.getTime();

    const diffMinutes = Math.floor(diffMs / 1000 / 60);
    const diffHours = Math.floor(diffMinutes / 60);
    const diffDays = Math.floor(diffHours / 24);
    const diffMonths = Math.floor(diffDays / 30);

    if (diffMinutes < 1) return 'last seen just now';
    if (diffMinutes < 60) return `last seen ${diffMinutes} min ago`;
    if (diffHours < 24) return `last seen ${diffHours} h ago`;
    if (diffDays < 30) return `last seen ${diffDays} d ago`;

    return `last seen ${diffMonths} mo ago`;
  };

  const getChatStatus = () => {
    if (!selectedConv) return '';
    if (selectedConv.type === 'saved' || selectedConv.is_saved === true) {
      return '';
    }

    const userId = String(selectedConv.user_id);

    if (String(typingUserId) === userId) {
      return 'typing...';
    }

    if (onlineUsers.includes(userId)) {
      return 'online';
    }

    return formatLastSeen(lastSeenMap[userId] || selectedConv.last_seen);
  };

  const getGroupTypingStatus = () => {
    if (selectedConv?.type !== 'group' || !typingUserId) return '';

    const member = groupInfo?.members?.find(
      (item) => String(item.id) === String(typingUserId)
    );
    const name =
      typingUserName || member?.display_name || member?.username || '';

    return name
      ? t('group_user_typing', language).replace('{name}', name)
      : t('typing', language);
  };

useEffect(() => {
  if (!isInCall) return;

  setTimeout(() => {
    attachVideoStreams();
  }, 100);
}, [isInCall, isFakeFullscreen, attachVideoStreams]);

  useEffect(() => {
    const controller = new AbortController();
    refreshConversations({ openFirst: true, signal: controller.signal }).catch((error) => {
      if (!controller.signal.aborted) console.error('Failed to load chats:', error);
    });
    return () => {
      controller.abort();
      historyAbortRef.current?.abort();
    };
  }, []);

  useEffect(() => {
    if (!selectedUserId || conversations.length === 0) return;

    const conv = conversations.find(
      (c) => String(c.user_id) === String(selectedUserId)
    );

    if (!conv) return;

    if (String(selectedConv?.id) === String(conv.id)) return;

    setSelectedConv(conv);
    loadMessages(conv.id);
  }, [selectedUserId, conversations, selectedConv?.id]);

  useEffect(() => {
  if (!selectedConversationId || conversations.length === 0) return;

  const conv = conversations.find(
    (c) => String(c.id) === String(selectedConversationId)
  );

  if (!conv) return;

  if (String(selectedConv?.id) === String(conv.id)) return;

  setSelectedConv(conv);
  loadMessages(conv.id);
  setSelectedConversationId?.(null);
}, [selectedConversationId, conversations, selectedConv?.id]);

  useEffect(() => {
    const usesMouseHover = window.matchMedia(
      '(hover: hover) and (pointer: fine)'
    ).matches;
    if (usesMouseHover) return undefined;

    const handleClickOutsideEmoji = (e) => {
      if (
        showChatEmoji &&
        chatEmojiRef.current &&
        !chatEmojiRef.current.contains(e.target)
      ) {
        setShowChatEmoji(false);
      }
    };

    document.addEventListener('mousedown', handleClickOutsideEmoji);

    return () => {
      document.removeEventListener('mousedown', handleClickOutsideEmoji);
    };
  }, [showChatEmoji]);

  useEffect(() => {
    const handleTyping = ({ conversationId, userId, displayName }) => {
      if (
        String(conversationId) === String(selectedConv?.id) &&
        String(userId) !== String(currentUser?.id)
      ) {
        setTypingUserId(String(userId));
        setTypingUserName(String(displayName || ''));
      }
    };

    const handleStopTyping = ({ conversationId, userId }) => {
      if (
        String(conversationId) === String(selectedConv?.id) &&
        String(userId) !== String(currentUser?.id)
      ) {
        setTypingUserId(null);
        setTypingUserName('');
      }
    };

    socket.on('typing', handleTyping);
    socket.on('stopTyping', handleStopTyping);

    return () => {
      socket.off('typing', handleTyping);
      socket.off('stopTyping', handleStopTyping);
    };
  }, [selectedConv?.id, currentUser?.id]);

  useEffect(() => {
    const handleOnlineUsers = ({ users }) => {
      setOnlineUsers(users.map(String));
    };

    const handleUserOnline = ({ userId }) => {
      const id = String(userId);

      setOnlineUsers((prev) => {
        if (prev.includes(id)) return prev;
        return [...prev, id];
      });
    };

    const handleUserOffline = ({ userId, lastSeen }) => {
      const id = String(userId);

      setOnlineUsers((prev) => prev.filter((item) => item !== id));

      setLastSeenMap((prev) => ({
        ...prev,
        [id]: lastSeen,
      }));
    };

    socket.on('onlineUsers', handleOnlineUsers);
    socket.on('userOnline', handleUserOnline);
    socket.on('userOffline', handleUserOffline);

    socket.emit('getOnlineUsers');

    return () => {
      socket.off('onlineUsers', handleOnlineUsers);
      socket.off('userOnline', handleUserOnline);
      socket.off('userOffline', handleUserOffline);
    };
  }, []);

  useEffect(() => {
    function handleNewMessage(data) {
      if (data.messageRequest) {
        if (String(data.conversationId) === String(selectedConv?.id)) {
          cancelMessageLoad();
          setRequestGate({ id: String(data.conversationId), pending: true });
          setRequestError(false);
          setMessages([]);
        }
        refreshConversations();
        return;
      }
      const isMyMessage =
        String(data.message.sender_id) === String(currentUser?.id);

      if (!isMyMessage) {
        playMessageSound();
      }

      if (String(data.conversationId) === String(selectedConv?.id)) {
        const wasAtBottom = isUserAtBottom();
        const shouldFollowMessage = isMyMessage || wasAtBottom;
        shouldScrollToBottomRef.current = shouldFollowMessage;

        appendMessageOnce(data.message);

        if (!isMyMessage) {
          unreadCompletedRef.current = false;
          setUnreadBoundaryId((previous) => previous ?? data.message.id);
          setUnreadMessageIds((previous) => [
            ...previous,
            String(data.message.id),
          ]);
          setUnreadRemaining((previous) => previous + 1);
          if (!shouldFollowMessage) setShowScrollButton(true);
        }
      } else {
        refreshConversations();
      }
    }

    function handleRequestResolved({ conversationId, action }) {
      if (String(conversationId) === String(selectedConv?.id)) {
        if (action === 'block') {
          cancelMessageLoad();
          setSelectedUserId?.(null);
          setSelectedConversationId?.(null);
          setSelectedConv(null);
          setMessages([]);
        } else {
          void loadMessages(conversationId).catch(console.error);
        }
      }
      void refreshConversations();
    }
    socket.on('newMessage', handleNewMessage);
    socket.on('messageRequestResolved', handleRequestResolved);

    return () => {
      socket.off('newMessage', handleNewMessage);
      socket.off('messageRequestResolved', handleRequestResolved);
    };
  }, [selectedConv, currentUser?.id]);

  useEffect(() => {
    const handleMessageDeleted = ({ conversationId, messageId }) => {
      if (String(conversationId) === String(selectedConv?.id)) {
        setMessages((previous) =>
          previous.filter((message) => String(message.id) !== String(messageId))
        );
        setMessageMenu((previous) =>
          String(previous?.message?.id) === String(messageId) ? null : previous
        );
        setUnreadMessageIds((previous) =>
          previous.filter((id) => String(id) !== String(messageId))
        );
      }

      // The deleted message may have been the conversation preview, so fetch
      // the new last message even when another chat is currently open.
      refreshConversations();
    };

    socket.on('messageDeleted', handleMessageDeleted);
    return () => socket.off('messageDeleted', handleMessageDeleted);
  }, [selectedConv?.id]);

  useEffect(() => {
    const handleReactionNotification = () => refreshConversations();
    socket.on('reactionNotification', handleReactionNotification);
    return () => socket.off('reactionNotification', handleReactionNotification);
  }, []);

  useEffect(() => {
  const handleMessagesRead = ({ conversationId, messageIds }) => {
    if (String(conversationId) !== String(selectedConv?.id)) return;

    setMessages((prev) =>
      prev.map((message) =>
        messageIds.includes(message.id)
          ? { ...message, status: 'read' }
          : message
      )
    );
  };

  socket.on('messagesRead', handleMessagesRead);

  return () => {
    socket.off('messagesRead', handleMessagesRead);
  };
}, [selectedConv?.id]);

useEffect(() => {
  const handleMessagesDelivered = ({ conversationId, messageIds }) => {
    if (String(conversationId) !== String(selectedConv?.id)) return;

    setMessages((prev) =>
      prev.map((message) =>
        messageIds.includes(message.id) && message.status === 'sent'
          ? { ...message, status: 'delivered' }
          : message
      )
    );
  };

  socket.on('messagesDelivered', handleMessagesDelivered);

  return () => {
    socket.off('messagesDelivered', handleMessagesDelivered);
  };
}, [selectedConv?.id]);

useEffect(() => {
  socket.on('messageReactionUpdated', applyMessageReactionUpdate);

  return () => {
    socket.off('messageReactionUpdated', applyMessageReactionUpdate);
  };
}, [selectedConv?.id, currentUser?.id]);

useLayoutEffect(() => {
  if (!unreadBoundaryId || !unreadPositionPendingRef.current) return;

  const container = messagesContainerRef.current;
  const marker = unreadMarkerRef.current;
  if (!container || !marker) return;

  const load = messageLoadRef.current;
  let frame;
  const positionMarker = () => {
    frame = undefined;
    if (load !== messageLoadRef.current || !unreadPositionPendingRef.current || unreadPositionCancelledRef.current) return;
    const containerRect = container.getBoundingClientRect();
    const markerRect = marker.getBoundingClientRect();
    container.scrollTop +=
      markerRect.top - containerRect.top - container.clientHeight * 0.25;
  };

  const schedulePosition = () => {
    if (frame == null && unreadPositionPendingRef.current) frame = requestAnimationFrame(positionMarker);
  };
  positionMarker();
  container.addEventListener('load', schedulePosition, true);
  container.addEventListener('loadedmetadata', schedulePosition, true);

  const finishTimer = window.setTimeout(() => {
    unreadPositionPendingRef.current = false;
  }, 2800);

  return () => {
    cancelAnimationFrame(frame);
    window.clearTimeout(finishTimer);
    container.removeEventListener('load', schedulePosition, true);
    container.removeEventListener('loadedmetadata', schedulePosition, true);
  };
}, [selectedConv?.id, unreadBoundaryId, messages.length]);

  useEffect(() => {
    const el = messagesContainerRef.current;
    if (!el) return;

    if (unreadPositionPendingRef.current) return;

    if (shouldScrollToBottomRef.current) {
      shouldScrollToBottomRef.current = false;
      pinMessagesToBottom(true);

      return;
    }

    if (isUserAtBottom()) {
      pinMessagesToBottom();
    }
  }, [messages]);

  useEffect(() => {
    const container = messagesContainerRef.current;
    if (!container) return;

    let frame;
    let lastTop = container.scrollTop;
    let scrolled = false;
    const scheduleCheck = () => {
      if (frame != null) return;
      frame = requestAnimationFrame(() => {
        frame = undefined;
        if (scrolled) {
          scrolled = false;
          lastTop = trackChatScroll(container, lastTop);
        }
        checkVisibleUnread(container);
      });
    };
    const onScroll = () => {
      scrolled = true;
      scheduleCheck();
    };
    const observer = hasUnreadMessages ? new ResizeObserver(scheduleCheck) : null;
    if (observer) {
      observer.observe(container);
      const composer = composerOverlayRef.current;
      if (composer) observer.observe(composer);
      container.addEventListener('load', scheduleCheck, true);
      container.addEventListener('loadedmetadata', scheduleCheck, true);
      document.addEventListener('visibilitychange', scheduleCheck);
      scheduleCheck();
    }
    container.addEventListener('scroll', onScroll, { passive: true });
    return () => {
      cancelAnimationFrame(frame);
      observer?.disconnect();
      container.removeEventListener('scroll', onScroll);
      container.removeEventListener('load', scheduleCheck, true);
      container.removeEventListener('loadedmetadata', scheduleCheck, true);
      document.removeEventListener('visibilitychange', scheduleCheck);
    };
  }, [selectedConv?.id, requestPending, requestChecking, requestLoadFailed, hasUnreadMessages, messages.length]);

  const videoCallContent =
  isInCall && isVideoCall ? (
    <div
      className={`video-call-box ${
        isFakeFullscreen ? 'fake-fullscreen' : ''
      }`}
      ref={videoCallBoxRef}
    >
      <div className="mobile-video-call-meta">
        {renderCallAvatar('mobile-video-call-avatar')}
        <div>
          <div className="mobile-call-name">
            {selectedConv?.display_name}
          </div>
          <div className="mobile-call-state">
            {formatCallDuration(callDuration)}
          </div>
        </div>
      </div>

      <video
        ref={remoteVideoRef}
        autoPlay
        playsInline
        className="remote-video"
      />

      <video
        ref={localVideoRef}
        autoPlay
        playsInline
        muted
        className={`local-video ${isCameraOff ? 'hidden' : ''}`}
      />

      <div className="video-call-controls">
        <button
          className={`video-control-btn ${isMuted ? 'active' : ''}`}
          onClick={toggleMute}
        >
          {isMuted ? <IoMicOff /> : <IoMic />}
        </button>

        <button
          className={`video-control-btn ${
            isCameraOff ? 'active' : ''
          }`}
          onClick={toggleCamera}
        >
          {isCameraOff ? <IoVideocamOff /> : <IoVideocam />}
        </button>

          {window.innerWidth <= 1024 && (
    <button
      className="video-control-btn"
      onClick={switchCamera}
    >
      <IoCameraReverseOutline />
    </button>
  )}

        <button
          className="video-control-btn"
          onClick={toggleFullscreen}
        >
          <IoExpand />
        </button>

        <button
          className="video-control-btn end-call-btn"
          onClick={endCall}
        >
          <IoCall />
        </button>
      </div>
    </div>
  ) : null;

  const audioCallContent =
    selectedConv &&
    !isVideoCall &&
    (isInCall || isCalling) ? (
      <div className="mobile-audio-call-screen">
        <div className="mobile-audio-call-bg" />

        <div className="mobile-audio-call-content">
          {renderCallAvatar('mobile-audio-call-avatar')}

          <div className="mobile-call-name">
            {selectedConv.display_name}
          </div>

          <div className="mobile-call-state">
            {isInCall ? formatCallDuration(callDuration) : callStatus || 'Calling...'}
          </div>

          <div className="mobile-audio-call-actions">
            <button
              className={`mobile-call-action ${isMuted ? 'active' : ''}`}
              onClick={toggleMute}
              type="button"
            >
              {isMuted ? <IoMicOff /> : <IoMic />}
              <span>{isMuted ? 'Muted' : 'Mute'}</span>
            </button>

            <button
              className="mobile-call-action end"
              onClick={endCall}
              type="button"
            >
              <IoCall />
              <span>End</span>
            </button>
          </div>
        </div>
      </div>
    ) : null;
  

  return (
    
      <div
        className={`chat-layout
          ${selectedConv ? 'chat-open' : ''}
          ${isDraggingImage ? 'dragging-image' : ''}
          ${showGroupInfo || showContactInfo || showGifSearch ? 'with-group-info' : ''}
        `}
        onClick={closeMessageMenu}
        onDragOver={handleDragOver}
        onDragLeave={handleDragLeave}
        onDrop={handleDropFile}
      >
      <ChatSidebar
          conversations={conversations}
          selectedConv={selectedConv}
          onlineUsers={onlineUsers}
          setSelectedUserId={setSelectedUserId}
          setSelectedConv={setSelectedConv}
          setTypingUserId={setTypingUserId}
          setMessageMenu={setMessageMenu}
          loadMessages={loadMessages}
          setDeleteDialogId={setDeleteDialogId}
          onBack={onBackToHome}
          setShowGroupInfo={setShowGroupInfo}
          setGroupInfo={setGroupInfo}
          language={language}
          refreshConversations={refreshConversations}
          onSearchResult={openSearchResult}
        />
      <div className="chat-window">
        {!requestPending && !requestChecking && !requestLoadFailed && pendingPhotos.length > 0 && <PhotoSendModal files={pendingPhotos} caption={text} onCaption={setText} onFiles={setPendingPhotos} language={language}
          onClose={() => setPendingPhotos([])} onSend={async () => {
            const batchId = crypto.randomUUID();
            for (let index = 0; index < pendingPhotos.length; index += 1) {
              await sendMessage({ file: pendingPhotos[index], caption: index === pendingPhotos.length - 1 ? text : '', batchId });
              setPendingPhotos((remaining) => remaining.slice(1));
            }
          }} />}
        {requestChecking || requestLoadFailed ? (
          <div className="message-request-screen">
            <button type="button" className="message-request-back secondary-btn" onClick={() => handleRequestAction('ignore')}>{t('close', language)}</button>
            {requestLoadFailed
              ? <button type="button" className="secondary-btn" onClick={() => loadMessages(selectedConv.id)}>{t('message_request_error', language)}</button>
              : <p role="status">{t('loading', language)}</p>}
          </div>
        ) : requestPending ? (
          <MessageRequestPanel
            name={selectedConv.display_name || selectedConv.username}
            language={language}
            busy={requestBusy}
            error={requestError}
            onAction={handleRequestAction}
          />
        ) : selectedConv ? (
          <>
            <ChatHeader
              selectedConv={selectedConv}
              onSearchResult={openSearchResult}
              onOpenUser={onOpenUser}
              onOpenGroupInfo={openGroupInfo}
              onOpenContactInfo={() => setShowContactInfo(true)}
              getChatStatus={getChatStatus}
              groupTypingStatus={getGroupTypingStatus()}
              language={language}
              isInCall={isInCall}
              isCalling={isCalling}
              endCall={endCall}
              startCall={startCall}
              callStatus={callStatus}
              callDuration={callDuration}
              isMuted={isMuted}
              toggleMute={toggleMute}
              switchCamera={switchCamera}
              setSelectedConv={setSelectedConv}
              isVideoCall={isVideoCall}
            />
            {audioCallContent}
            {!isFakeFullscreen && videoCallContent}
            <div className="messages-shell">
            <FloatingChatDate containerRef={messagesContainerRef} conversationId={selectedConv.id} language={language} />
            <div
              className="messages-list custom-scroll"
              ref={messagesContainerRef}
              onPointerDown={handleScrollInput}
              onWheel={(event) => {
                handleScrollInput();
                if (event.deltaY < 0 && event.currentTarget.scrollTop <= 0) void loadOlderMessages();
              }}
            >
              {messages.map((m, index) => {
              const isMine = String(m.sender_id) === String(currentUser?.id);
              const showDate = messageDayKey(m.created_at) && (index === 0 ||
                messageDayKey(m.created_at) !== messageDayKey(messages[index - 1].created_at));

              return (
                <div
                  key={m.id}
                  className="message-list-item"
                  data-message-id={m.id}
                  data-message-date={m.created_at}
                >
                  {showDate && <div className="chat-day-separator"><span className="chat-date-badge">{formatChatDate(m.created_at, language)}</span></div>}
                  {String(m.id) === String(unreadBoundaryId) && (
                    <div ref={unreadMarkerRef} className="unread-messages-divider">
                      <span>
                        {language === 'uk'
                          ? 'Непрочитані повідомлення'
                          : language === 'ru'
                            ? 'Непрочитанные сообщения'
                            : 'Unread messages'}
                      </span>
                    </div>
                  )}
                  <MessageBubble
                  message={m}
                  isMine={isMine}
                  isGroup={selectedConv?.type === 'group'}
                  currentUserId={currentUser?.id}
                  onOpenUser={onOpenUser}
                  onStartCall={(withVideo) =>
                    selectedConv?.type !== 'group' &&
                    selectedConv?.type !== 'saved' &&
                    selectedConv?.is_saved !== true &&
                    startCall(selectedConv.user_id, withVideo)
                  }
                  parseForwardMessage={parseForwardMessage}
                  parseReplyMessage={parseReplyMessage}
                  openMessageMenu={openMessageMenu}
                  setMessageReaction={setMessageReaction}
                  setOpenedImage={setOpenedImage}
                  setOpenedVideo={setOpenedVideo}
                  language={language}
                  highlightedMessageId={highlightedMessageId}
                  onReplyTargetClick={revealReplyTarget}
                  onReply={() => beginReply(m)}
                  onOpenMention={openMentionPrivateChat}
                  />
                </div>
              );
            })}

              <ForwardModal
                forwardMessageData={forwardMessageData}
                conversations={conversations}
                selectedConv={selectedConv}
                sendForwardMessage={sendForwardMessage}
                setForwardMessageData={setForwardMessageData}
                language={language}
              />

             <MessageContextMenu
                messageMenu={messageMenu}
                startReply={startReply}
                copyMessageText={copyMessageText}
                forwardMessage={forwardMessage}
                startEditMessage={startEditMessage}
                deleteMessage={deleteMessage}
                setMessageReaction={setMessageReaction}
                language={language}
              />

              <div ref={messagesEndRef} />
            </div>

            {(showScrollButton || unreadRemaining > 0 || replyReturnPosition) && (
              <button
                className="scroll-to-bottom-btn"
                onClick={scrollToBottom}
              >
                {unreadRemaining > 0 && (
                  <span className="scroll-unread-count">{unreadRemaining}</span>
                )}
                <IoArrowDown />
              </button>
            )}
            </div>

           <div className="chat-composer-overlay" ref={composerOverlayRef}>
           <ChatInput
                replyTo={replyTo}
                setReplyTo={setReplyTo}
                editingMessage={editingMessage}
                setEditingMessage={setEditingMessage}
                setText={setText}
                text={text}
                chatFile={chatFile}
                setChatFile={setChatFile}
                onSelectPhotos={setPendingPhotos}
                chatImageInputRef={chatImageInputRef}
                textareaRef={textareaRef}
                handleTextChange={handleTextChange}
                handlePasteImage={handlePasteImage}
                showChatEmoji={showChatEmoji}
                setShowChatEmoji={setShowChatEmoji}
                chatEmojiRef={chatEmojiRef}
                parseReplyMessage={parseReplyMessage}
                saveEditedMessage={saveEditedMessage}
                sendMessage={sendMessage}
                sendAudioMessage={sendAudioMessage}
                sendGif={sendGif}
                openGifSearch={openGifSearch}
                language={language}
                isGroup={selectedConv?.type === 'group'}
                groupMembers={groupInfo?.members || []}
              />

           </div>
          <MediaPreviewModal
              openedImage={openedImage}
              setOpenedImage={setOpenedImage}
              openedVideo={openedVideo}
              setOpenedVideo={setOpenedVideo}
            />
          </>
        ) : (
          <p>Select a chat</p>
        )}
      </div>
      {deleteDialogId && (
        <div className="modal-overlay">
          <div className="delete-chat-popup">
            <h3>Are you sure?</h3>
            <p>This chat will be deleted.</p>

            <div className="modal-actions">
              <button
                className="secondary-btn"
                onClick={() => setDeleteDialogId(null)}
              >
                Cancel
              </button>

              <button
                className="primary-btn"
                onClick={() => deleteConversation(deleteDialogId)}
              >
                Delete
              </button>
            </div>
          </div>
        </div>
      )}

      {showGifSearch && (
        <GifSearchPanel
          language={language}
          onSelect={sendGif}
          onClose={() => setGifSearchConversationId(null)}
        />
      )}
      {showGroupInfo && !showGifSearch && (
        
        <GroupInfoPanel
          groupInfo={groupInfo}
          currentUser={currentUser}
          onlineUsers={onlineUsers}
          onClose={() => setShowGroupInfo(false)}
          onOpenUser={onOpenUser}
          onGroupDeletedOrLeft={handleGroupDeletedOrLeft}
          language={language}
        />
      )}
      {showContactInfo &&
        !showGifSearch &&
        selectedConv &&
        selectedConv.type !== 'group' && (
        <ContactInfoPanel
          key={selectedConv.id}
          conversation={selectedConv}
          onOpenUser={onOpenUser}
          onDeleteConversation={() => setDeleteDialogId(selectedConv.id)}
          onlineUsers={onlineUsers}
          language={language}
          onClose={(closeChat) => {
            setShowContactInfo(false);
            if (closeChat) {
              cancelMessageLoad();
              setSelectedConv(null);
            }
          }}
          onStartCall={(withVideo) => startCall(selectedConv.user_id, withVideo)}
        />
      )}
      {isFakeFullscreen && videoCallContent &&
        createPortal(videoCallContent, document.body)}
    </div>
  );
}

export default Chat;
import { getIdentityAvatarStyle } from '../utils/identityColors';
import { parseReplyMessage } from '../utils/replyMessage';
import PhotoSendModal from './chat/PhotoSendModal';
