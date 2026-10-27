  const pool = require('./db');
  const express = require('express');
  const authRoutes = require('./routes/auth.routes');
  const cors = require('cors');
  const postRoutes = require('./routes/post.routes');
  const userRoutes = require('./routes/user.routes');
  const followRoutes = require('./routes/follow.routes');
  const path = require('path');
  const messageRoutes = require('./routes/message.routes');
  const http = require('http');
  const { Server } = require('socket.io');
  const photoRoutes = require('./routes/photo.routes');
  const photoLikeRoutes = require('./routes/photoLike.routes');
  const photoCommentRoutes = require('./routes/photoComment.routes');
  const postCommentRoutes = require('./routes/postComment.routes');
  const notificationRoutes = require('./routes/notification.routes');
  const groupChatRoutes = require('./routes/groupChat.routes');
  const safetyRoutes = require('./routes/safety.routes');
  const gifRoutes = require('./routes/gif.routes');
  const { areUsersBlocked } = require('./models/safety.model');
  const {
    markIncomingMessagesAsDelivered,
    ensureMessageReactionsTable,
    setMessageReaction,
    upsertMessageReactionNotification,
    isConversationNotificationsMuted,
    findOrCreateConversation,
    createMessage,
    getMessageById,
  } = require('./models/message.model');
  const {
    getFcmTokensByUserId,
    getUserById,
    savePendingCall,
    getPendingCall,
    deletePendingCall,
  } = require('./models/user.model');
  const { deleteInvalidFcmToken } = require('./utils/fcmToken');

  require('dotenv').config();


  const app = express();

  app.use('/api/follow', followRoutes);
  app.use(cors());
  app.use(express.json());
  app.use(
    '/uploads',
    express.static(path.join(__dirname, '..', 'public', 'uploads'), {
      maxAge: '1y',
      immutable: true,
      etag: true,
    }),
  );
  app.use('/api/users', userRoutes);
  app.use('/api/follows', followRoutes);
  app.use('/api/auth', authRoutes);
  app.use('/api/notifications', notificationRoutes);
  app.use('/api/photos', photoRoutes);
  app.use('/api/photos', photoLikeRoutes);
  app.use('/api/photos', photoCommentRoutes);
  app.use('/api/messages', messageRoutes);
  app.use('/api/group-chats', groupChatRoutes);
  app.use('/api/safety', safetyRoutes);
  app.use('/api/gifs', gifRoutes);
  app.use('/api/link-preview', require('./routes/linkPreview.routes'));
  app.use('/api/posts', postCommentRoutes);
  app.use('/api/posts', postRoutes);
  app.get('/', (req, res) => {
    res.send('Freedom API is running 🚀');
  });

  const { messaging } = require('./utils/firebaseAdmin');

    app.post('/api/test-push', async (req, res) => {
      try {
        const { token } = req.body;

        if (!token) {
          return res.status(400).json({
            message: 'Token is required',
          });
        }

        const result = await messaging.send({
          token,
          notification: {
            title: 'Freedom',
            body: 'Test push notification',
          },
          data: {
            type: 'test',
          },
        });

        res.json({
          message: 'Push sent',
          result,
        });
      } catch (error) {
        console.error('Test push error:', error);
        res.status(500).json({
          message: 'Push error',
          error: error.message,
        });
      }
    });

    app.get('/api/pending-call/:callerId', async (req, res) => {
  try {
    const authHeader = req.headers.authorization || '';
    const token = authHeader.replace('Bearer ', '');

    if (!token) {
      return res.status(401).json({ message: 'Unauthorized' });
    }

    const jwt = require('jsonwebtoken');
    const decoded = jwt.verify(token, process.env.JWT_SECRET);

    const receiverId = decoded.id;
    const callerId = req.params.callerId;

    const pendingCall = await getPendingCall(receiverId, callerId);

    if (!pendingCall) {
      return res.status(404).json({
        message: 'Pending call not found',
      });
    }

    res.json({
      callerId: pendingCall.caller_id,
      receiverId: pendingCall.receiver_id,
      offer: pendingCall.offer,
      withVideo: pendingCall.with_video,
      callCreatedAtMs: getPendingCallCreatedAtMs(pendingCall),
      callSessionId: getPendingCallSessionId(
        pendingCall.caller_id,
        pendingCall.receiver_id
      ),
      iceCandidates: getPendingCallIceCandidates(
        pendingCall.caller_id,
        pendingCall.receiver_id
      ),
    });
  } catch (error) {
    res.status(500).json({
      message: 'Error getting pending call',
      error: error.message,
    });
  }
});

  const server = http.createServer(app);

  const io = new Server(server, {
    cors: {
      origin: '*',
    },
  });

  app.set('io', io);
  const onlineUsers = new Map();
  const foregroundSockets = new Map();
  const CALL_TIMEOUT_MS = 30000;
  const ACTIVE_CALL_DISCONNECT_GRACE_MS = 15000;
  const pendingCallTimeouts = new Map();
  const pendingCallSessionIds = new Map();
  const pendingCallSignalingVersions = new Map();
  const incomingCallDeliveryStates = new Map();
  const activeCallsByUser = new Map();
  const activeCallDisconnectTimers = new Map();
  const callAnswerDeliveryStates = new Map();
  const recentCallLogEvents = new Map();
  // ICE candidates are normally delivered over Socket.IO. A device woken by FCM
  // Keep every early candidate until the receiver has answered. A socket can
  // already be connected while Flutter is still navigating to CallScreen.
  const pendingCallIceCandidates = new Map();

  function clearIncomingCallDelivery(callSessionId) {
    if (!callSessionId) return;

    const key = String(callSessionId);
    const state = incomingCallDeliveryStates.get(key);
    if (state?.timers) {
      state.timers.forEach((timer) => clearTimeout(timer));
    }
    incomingCallDeliveryStates.delete(key);
  }

  function getPendingCallIceKey(callerId, receiverId) {
    return `${callerId}:${receiverId}`;
  }

  function clearPendingCallIceCandidates(callerId, receiverId) {
    pendingCallIceCandidates.delete(
      getPendingCallIceKey(callerId, receiverId)
    );
  }

  function setPendingCallSessionId(callerId, receiverId, callSessionId) {
    if (!callerId || !receiverId || !callSessionId) return;

    pendingCallSessionIds.set(
      getPendingCallTimeoutKey(callerId, receiverId),
      String(callSessionId)
    );
  }

  function getPendingCallSessionId(callerId, receiverId) {
    return pendingCallSessionIds.get(
      getPendingCallTimeoutKey(callerId, receiverId)
    );
  }

  function clearPendingCallSessionId(callerId, receiverId) {
    const key = getPendingCallTimeoutKey(callerId, receiverId);
    pendingCallSessionIds.delete(key);
    pendingCallSignalingVersions.delete(key);
  }

  function storePendingCallIceCandidate(callerId, receiverId, candidate) {
    const key = getPendingCallIceKey(callerId, receiverId);
    const candidates = pendingCallIceCandidates.get(key) || [];
    const candidateValue = candidate?.candidate;

    if (
      candidateValue &&
      !candidates.some((item) => item?.candidate === candidateValue)
    ) {
      candidates.push(candidate);
      pendingCallIceCandidates.set(key, candidates);
      return true;
    }

    return false;
  }

  function getPendingCallIceCandidates(callerId, receiverId) {
    return [
      ...(pendingCallIceCandidates.get(
        getPendingCallIceKey(callerId, receiverId)
      ) || []),
    ];
  }

  function getOnlineUserIds() {
      return Array.from(foregroundSockets.keys());
  }

  function hasOnlineSockets(userId) {
    const sockets = onlineUsers.get(String(userId));
    return Boolean(sockets && sockets.size > 0);
  }

  function normalizeCallUserId(userId) {
    return userId == null ? null : String(userId);
  }

  function getActiveCallKey(userA, userB) {
    const ids = [String(userA), String(userB)].sort();
    return `${ids[0]}:${ids[1]}`;
  }

  function setActiveCall(
    userA,
    userB,
    withVideo = false,
    callSessionId = null,
    callerId = null,
    receiverId = null,
    signalingVersion = 1
  ) {
    const firstUserId = normalizeCallUserId(userA);
    const secondUserId = normalizeCallUserId(userB);

    if (!firstUserId || !secondUserId) return null;

    const call = {
      key: getActiveCallKey(firstUserId, secondUserId),
      users: [firstUserId, secondUserId],
      withVideo: Boolean(withVideo),
      callSessionId: callSessionId ? String(callSessionId) : null,
      callerId: normalizeCallUserId(callerId),
      receiverId: normalizeCallUserId(receiverId),
      answer: null,
      answerId: null,
      signalingVersion: Number(signalingVersion) || 1,
      connectedUsers: new Set(),
      startedAt: Date.now(),
    };

    activeCallsByUser.set(firstUserId, call);
    activeCallsByUser.set(secondUserId, call);
    clearActiveCallDisconnectTimer(firstUserId);
    clearActiveCallDisconnectTimer(secondUserId);

    return call;
  }

  function getActiveCallForUser(userId) {
    return activeCallsByUser.get(String(userId));
  }

  function getOtherActiveCallUser(call, userId) {
    const id = String(userId);
    return call?.users?.find((item) => item !== id) || null;
  }

  function callAnswerPayload(call) {
    if (!call?.answer) return null;
    return {
      answer: call.answer,
      from: call.receiverId,
      to: call.callerId,
      callSessionId: call.callSessionId,
    };
  }

  function clearCallAnswerDelivery(callSessionId) {
    if (!callSessionId) return;
    const key = String(callSessionId);
    const state = callAnswerDeliveryStates.get(key);
    state?.timers?.forEach((timer) => clearTimeout(timer));
    callAnswerDeliveryStates.delete(key);
  }

  function sendStoredCallAnswer(call, target = null) {
    const payload = callAnswerPayload(call);
    if (!payload || !call?.callerId) return false;

    if (target) {
      target.emit('callAnswered', payload);
    } else {
      io.to(`user_${call.callerId}`).emit('callAnswered', payload);
    }
    return true;
  }

  function scheduleCallAnswerDelivery(call) {
    if (!call?.callSessionId || !call.answer) return;
    clearCallAnswerDelivery(call.callSessionId);

    const state = { acknowledged: false, timers: [] };
    callAnswerDeliveryStates.set(String(call.callSessionId), state);

    [1000, 3000, 7000, 12000].forEach((delayMs, index) => {
      const timer = setTimeout(() => {
        const currentState = callAnswerDeliveryStates.get(
          String(call.callSessionId)
        );
        const activeCall = getActiveCallForUser(call.callerId);
        if (
          !currentState ||
          currentState.acknowledged ||
          activeCall !== call
        ) {
          return;
        }

        sendStoredCallAnswer(call);
        console.log('CALL ANSWER RETRY SENT:', {
          to: call.callerId,
          attempt: index + 2,
          callSessionId: call.callSessionId,
        });
      }, delayMs);
      state.timers.push(timer);
    });
  }

  function replayStoredIceCandidates(socket, call, userId) {
    if ((call?.signalingVersion || 1) < 2) return 0;
    const otherUserId = getOtherActiveCallUser(call, userId);
    if (!otherUserId) return 0;

    const candidates = getPendingCallIceCandidates(otherUserId, userId);
    candidates.forEach((candidate) => {
      socket.emit('iceCandidate', {
        candidate,
        from: otherUserId,
        to: String(userId),
        callSessionId: call.callSessionId,
      });
    });
    return candidates.length;
  }

  function clearActiveCall(userA, userB) {
    const call =
      getActiveCallForUser(userA) ||
      getActiveCallForUser(userB);

    const users = call?.users || [userA, userB].filter((item) => item != null);

    clearCallAnswerDelivery(call?.callSessionId);

    users.forEach((userId) => {
      activeCallsByUser.delete(String(userId));
      clearActiveCallDisconnectTimer(userId);
    });
  }

  function clearActiveCallDisconnectTimer(userId) {
    const id = String(userId);
    const timer = activeCallDisconnectTimers.get(id);

    if (timer) {
      clearTimeout(timer);
      activeCallDisconnectTimers.delete(id);
    }
  }

  function scheduleActiveCallDisconnect(userId) {
    const id = String(userId);
    const call = getActiveCallForUser(id);
    const otherUserId = getOtherActiveCallUser(call, id);

    if (!call || !otherUserId || activeCallDisconnectTimers.has(id)) return;

    io.to(`user_${otherUserId}`).emit('callReconnecting', {
      from: id,
      to: otherUserId,
      callSessionId: call.callSessionId,
      timeoutMs: ACTIVE_CALL_DISCONNECT_GRACE_MS,
    });

    const timer = setTimeout(() => {
      activeCallDisconnectTimers.delete(id);

      if (hasOnlineSockets(id)) {
        io.to(`user_${otherUserId}`).emit('callReconnected', {
          from: id,
          to: otherUserId,
          callSessionId: call.callSessionId,
        });
        return;
      }

      const currentCall = getActiveCallForUser(id);
      const currentOtherUserId = getOtherActiveCallUser(currentCall, id);

      if (!currentCall || currentOtherUserId !== otherUserId) return;

      console.log('ACTIVE CALL DISCONNECT TIMEOUT:', {
        from: id,
        to: otherUserId,
      });

      io.to(`user_${otherUserId}`).emit('callEnded', {
        from: id,
        to: otherUserId,
        reason: 'disconnect',
      });

      clearActiveCall(id, otherUserId);
    }, ACTIVE_CALL_DISCONNECT_GRACE_MS);

    activeCallDisconnectTimers.set(id, timer);
  }

  function getForegroundSocketIds(userId) {
    return Array.from(foregroundSockets.get(String(userId)) || []);
  }

  // A reaction is already visible live over Socket.IO when the author is
  // looking at this exact conversation.  Do not create a second, unread
  // notification (or wake the device with FCM) in that case.
  function isUserViewingConversation(userId, conversationId) {
    const roomName = `conversation_${conversationId}`;

    return getForegroundSocketIds(userId).some((socketId) => {
      const userSocket = io.sockets.sockets.get(socketId);
      return Boolean(userSocket?.rooms?.has(roomName));
    });
  }

  function setSocketForeground(socket, isForeground) {
    const userId = socket.userId;
    if (!userId) return;

    const id = String(userId);

    if (isForeground) {
      if (!foregroundSockets.has(id)) {
        foregroundSockets.set(id, new Set());
      }

      foregroundSockets.get(id).add(socket.id);
      return;
    }

    if (!foregroundSockets.has(id)) return;

    foregroundSockets.get(id).delete(socket.id);

    if (foregroundSockets.get(id).size === 0) {
      foregroundSockets.delete(id);
    }
  }

async function sendFcmToTokens(tokens, buildMessage, label) {
  let sent = 0;

  await Promise.all(
    tokens.map(async (token) => {
      try {
        await messaging.send(buildMessage(token));
        sent += 1;
      } catch (error) {
        try {
          if (await deleteInvalidFcmToken(error, token)) {
            console.log(`${label}: DELETED INVALID FCM TOKEN`);
            return;
          }
        } catch (deleteError) {
          console.error('DELETE INVALID FCM TOKEN ERROR:', deleteError.message);
        }

        console.error(`${label} TOKEN ERROR:`, error.message);
      }
    })
  );

  return sent;
}

async function sendReactionPush({
  recipientId,
  actor,
  conversationId,
  reaction,
  targetType = 'message',
}) {
  const tokens = await getFcmTokensByUserId(recipientId);
  if (!tokens.length) return;
  const name = actor?.display_name || actor?.username || 'Someone';
  await sendFcmToTokens(
    tokens,
    (token) => ({
      token,
      notification: {
        title: name,
        body: `${name} reacted ${reaction} to your message`,
      },
      data: {
        type: 'reaction',
        conversationId: String(conversationId),
        senderId: String(actor?.id || ''),
        senderName: String(name),
        senderAvatar: String(actor?.avatar || ''),
        reaction: String(reaction),
        reactionTarget: String(targetType),
        messageText: `${name} reacted ${reaction} to your message`,
      },
      android: {
        priority: 'high',
        ttl: 24 * 60 * 60 * 1000,
        notification: {
          channelId: 'messages',
          priority: 'high',
          tag: `conversation_${conversationId}`,
        },
      },
    }),
    'REACTION PUSH'
  );
}

async function sendIncomingCallPush({
  receiverId,
  callerId,
  withVideo,
  callCreatedAtMs,
  callSessionId,
  caller,
  attempt = 1,
}) {
  const tokens = await getFcmTokensByUserId(receiverId);
  if (tokens.length === 0) {
    console.log('NO FCM TOKENS FOR USER:', receiverId);
    return 0;
  }

  const sent = await sendFcmToTokens(
    tokens,
    (token) => ({
      token,
      data: {
        type: 'incoming_call',
        callerId: String(callerId),
        withVideo: String(withVideo),
        callCreatedAtMs: String(callCreatedAtMs),
        callTimeoutMs: String(CALL_TIMEOUT_MS),
        callSessionId: String(callSessionId),
        callerName:
          caller?.display_name || caller?.username || `User ${callerId}`,
        callerAvatar: caller?.avatar || '',
      },
      android: {
        priority: 'high',
        ttl: CALL_TIMEOUT_MS + 5000,
        // A session-specific key prevents a newer call from replacing an older
        // call that Android has not delivered yet.
        collapseKey: `incoming_call_${callSessionId}`,
      },
    }),
    attempt === 1 ? 'FCM CALL PUSH' : `FCM CALL PUSH RETRY ${attempt}`
  );

  console.log(attempt === 1 ? 'FCM CALL PUSH SENT:' : 'FCM CALL PUSH RETRY SENT:', {
    to: receiverId,
    tokens: tokens.length,
    sent,
    attempt,
    callSessionId: String(callSessionId),
  });
  return sent;
}

function scheduleIncomingCallPushRetries(payload) {
  const sessionId = String(payload.callSessionId);
  clearIncomingCallDelivery(sessionId);

  const state = { acknowledged: false, timers: [] };
  incomingCallDeliveryStates.set(sessionId, state);

  [4000, 10000].forEach((delayMs, index) => {
    const timer = setTimeout(async () => {
      const currentState = incomingCallDeliveryStates.get(sessionId);
      if (!currentState || currentState.acknowledged) return;

      try {
        const pendingCall = await getPendingCall(
          payload.receiverId,
          payload.callerId
        );
        const pendingSessionId = getPendingCallSessionId(
          payload.callerId,
          payload.receiverId
        );

        if (
          !pendingCall ||
          !pendingSessionId ||
          String(pendingSessionId) !== sessionId
        ) {
          clearIncomingCallDelivery(sessionId);
          return;
        }

        await sendIncomingCallPush({ ...payload, attempt: index + 2 });
      } catch (error) {
        console.error('FCM CALL PUSH RETRY ERROR:', {
          to: payload.receiverId,
          attempt: index + 2,
          callSessionId: sessionId,
          error: error.message,
        });
      }
    }, delayMs);

    state.timers.push(timer);
  });
}

async function sendCallCancelPush(
  userId,
  callerId,
  {
    showMissedNotification = false,
    withVideo = false,
    callSessionId = null,
    reason = null,
  } = {}
) {
  try {
    const tokens = await getFcmTokensByUserId(userId);

    if (tokens.length === 0) return;

    const caller = showMissedNotification
      ? await getCallUserSummary(callerId)
      : null;
    const recipient = showMissedNotification
      ? await getCallUserSummary(userId)
      : null;
    const callerName =
      caller?.display_name || caller?.username || `User ${callerId}`;
    const { title, body } = missedCallCopy(
      recipient?.language,
      withVideo,
      callerName
    );

    const sent = await sendFcmToTokens(
      tokens,
      (token) => ({
        token,
        data: {
          type: 'call_cancel',
          callerId: callerId ? String(callerId) : '',
          callSessionId: callSessionId ? String(callSessionId) : '',
          ...(reason ? { reason: String(reason) } : {}),
          ...(showMissedNotification
            ? {
                missedNotification: 'true',
                callerName,
                callerAvatar: caller?.avatar || '',
                withVideo: String(Boolean(withVideo)),
              }
            : {}),
        },
        android: {
          priority: 'high',
          ttl: showMissedNotification ? 24 * 60 * 60 * 1000 : 60 * 1000,
        },
      }),
      'FCM CALL CANCEL'
    );

    console.log('FCM CALL CANCEL SENT:', {
      to: userId,
      tokens: tokens.length,
      sent,
    });
  } catch (error) {
    console.error('FCM CALL CANCEL ERROR:', error.message);
  }
}

async function getCallUserSummary(userId) {
  try {
    const result = await pool.query(
      'SELECT id, username, avatar, display_name, language FROM users WHERE id = $1',
      [userId]
    );

    return result.rows[0] || null;
  } catch (error) {
    console.error('GET CALL USER SUMMARY ERROR:', error.message);
    return null;
  }
}

function missedCallCopy(language, withVideo, callerName) {
  const normalizedLanguage = language === 'uk' || language === 'ru'
    ? language
    : 'en';
  const copy = {
    en: {
      title: 'Missed call',
      audio: 'Missed audio call from',
      video: 'Missed video call from',
    },
    uk: {
      title: 'Пропущений виклик',
      audio: 'Пропущений аудіовиклик від',
      video: 'Пропущений відеовиклик від',
    },
    ru: {
      title: 'Пропущенный вызов',
      audio: 'Пропущенный аудиовызов от',
      video: 'Пропущенный видеовызов от',
    },
  }[normalizedLanguage];

  return {
    title: copy.title,
    body: `${withVideo ? copy.video : copy.audio} ${callerName}`,
  };
}

async function sendMissedCallPush(
  userId,
  callerId,
  withVideo = false,
  callSessionId = null
) {
  try {
    const tokens = await getFcmTokensByUserId(userId);

    if (tokens.length === 0) return;

    const caller = await getCallUserSummary(callerId);
    const recipient = await getCallUserSummary(userId);
    const callerName =
      caller?.display_name || caller?.username || `User ${callerId}`;
    const { title, body } = missedCallCopy(
      recipient?.language,
      withVideo,
      callerName
    );

    const sent = await sendFcmToTokens(
      tokens,
      (token) => ({
        token,
        data: {
          type: 'missed_call',
          callerId: callerId ? String(callerId) : '',
          callSessionId: callSessionId ? String(callSessionId) : '',
          callerName,
          callerAvatar: caller?.avatar || '',
          withVideo: String(Boolean(withVideo)),
        },
        android: {
          priority: 'high',
          ttl: 24 * 60 * 60 * 1000,
        },
      }),
      'FCM MISSED CALL'
    );

    console.log('FCM MISSED CALL SENT:', {
      to: userId,
      tokens: tokens.length,
      sent,
    });
  } catch (error) {
    console.error('FCM MISSED CALL ERROR:', error.message);
  }
}

function getPendingCallTimeoutKey(callerId, receiverId) {
  return `${callerId}:${receiverId}`;
}

function getPendingCallCreatedAtMs(pendingCall) {
  if (!pendingCall?.created_at) return null;

  const createdAt = pendingCall.created_at;

  if (createdAt instanceof Date) {
    return createdAt.getTime();
  }

  return new Date(createdAt).getTime();
}

function clearPendingCallTimeout(callerId, receiverId) {
  const key = getPendingCallTimeoutKey(callerId, receiverId);
  const timeout = pendingCallTimeouts.get(key);

  if (timeout) {
    clearTimeout(timeout);
    pendingCallTimeouts.delete(key);
  }
}

async function getPendingCallForUser(userId) {
  const result = await pool.query(
    `
    SELECT *
    FROM pending_calls
    WHERE caller_id = $1 OR receiver_id = $1
    ORDER BY created_at DESC
    LIMIT 1
    `,
    [userId]
  );

  return result.rows[0];
}

function callLogKey(userA, userB) {
  const first = Math.min(Number(userA), Number(userB));
  const second = Math.max(Number(userA), Number(userB));
  return `${first}:${second}`;
}

async function emitCallLogMessage({
  callerId,
  receiverId,
  actorId,
  status,
  durationSeconds = 0,
  withVideo = false,
}) {
  if (!callerId || !receiverId || !actorId || !status) return;

  const key = callLogKey(callerId, receiverId);
  const now = Date.now();
  const lastAt = recentCallLogEvents.get(key) || 0;

  if (now - lastAt < 2500) return;
  recentCallLogEvents.set(key, now);

  setTimeout(() => {
    if (recentCallLogEvents.get(key) === now) {
      recentCallLogEvents.delete(key);
    }
  }, 3000);

  try {
    const conversation = await findOrCreateConversation(callerId, receiverId);
    const text = [
      'CALL_EVENT',
      status,
      callerId,
      receiverId,
      Math.max(0, Number(durationSeconds) || 0),
      withVideo ? 'video' : 'audio',
    ].join('|');

    const message = await createMessage({
      conversationId: conversation.id,
      senderId: actorId,
      text,
    });

    const fullMessage = await getMessageById(message.id, actorId);
    const payload = {
      conversationId: conversation.id,
      message: fullMessage,
    };

    const conversationRoom = io.sockets.adapter.rooms.get(
      `conversation_${conversation.id}`
    );

    io.to(`conversation_${conversation.id}`).emit('newMessage', payload);

    [callerId, receiverId].forEach((userId) => {
      const userRoom = io.sockets.adapter.rooms.get(`user_${userId}`);
      if (!userRoom) return;

      userRoom.forEach((socketId) => {
        if (conversationRoom && conversationRoom.has(socketId)) return;
        io.to(socketId).emit('newMessage', payload);
      });
    });
  } catch (error) {
    console.error('CALL LOG MESSAGE ERROR:', error.message);
  }
}

function schedulePendingCallTimeout({ callerId, receiverId, createdAtMs }) {
  clearPendingCallTimeout(callerId, receiverId);

  const key = getPendingCallTimeoutKey(callerId, receiverId);
  const timeout = setTimeout(async () => {
    try {
      pendingCallTimeouts.delete(key);

      const pendingCall = await getPendingCall(receiverId, callerId);

      if (!pendingCall) return;

      const pendingCreatedAtMs = getPendingCallCreatedAtMs(pendingCall);
      const pendingCallSessionId = getPendingCallSessionId(
        callerId,
        receiverId
      );

      if (pendingCreatedAtMs !== createdAtMs) {
        console.log('CALL AUTO TIMEOUT SKIPPED STALE TIMER:', {
          from: callerId,
          to: receiverId,
        });
        return;
      }

      await deletePendingCall(receiverId, callerId);
      clearPendingCallIceCandidates(callerId, receiverId);
      clearIncomingCallDelivery(pendingCallSessionId);
      clearPendingCallSessionId(callerId, receiverId);
      await emitCallLogMessage({
        callerId,
        receiverId,
        actorId: callerId,
        status: 'missed',
      });

      io.to(`user_${callerId}`).emit('callEnded', {
        from: receiverId,
        to: callerId,
        callSessionId: pendingCallSessionId,
      });
      await sendMissedCallPush(
        receiverId,
        callerId,
        pendingCall.with_video,
        pendingCallSessionId
      );

      console.log('CALL AUTO TIMEOUT:', {
        from: callerId,
        to: receiverId,
      });
    } catch (error) {
      console.error('CALL AUTO TIMEOUT ERROR:', error.message);
    }
  }, CALL_TIMEOUT_MS);

  pendingCallTimeouts.set(key, timeout);
}

app.post('/api/calls/incoming-received', async (req, res) => {
  try {
    const authHeader = req.headers.authorization || '';
    const token = authHeader.replace('Bearer ', '');
    if (!token) return res.status(401).json({ message: 'Unauthorized' });

    const jwt = require('jsonwebtoken');
    const decoded = jwt.verify(token, process.env.JWT_SECRET);
    const receiverId = decoded.id;
    const { callerId, callSessionId } = req.body;

    if (!callerId || !callSessionId) {
      return res.status(400).json({ message: 'Call identifiers are required' });
    }

    const pendingSessionId = getPendingCallSessionId(callerId, receiverId);
    if (
      pendingSessionId &&
      String(pendingSessionId) !== String(callSessionId)
    ) {
      console.log('INCOMING CALL DELIVERY ACK IGNORED STALE SESSION:', {
        callerId,
        receiverId,
        callSessionId,
        pendingSessionId,
      });
      return res.json({ message: 'Stale call ignored' });
    }

    const state = incomingCallDeliveryStates.get(String(callSessionId));
    if (state) {
      state.acknowledged = true;
      state.timers.forEach((timer) => clearTimeout(timer));
      state.timers = [];
    }

    console.log('INCOMING CALL DELIVERY ACK:', {
      callerId,
      receiverId,
      callSessionId: String(callSessionId),
    });
    return res.json({ message: 'Incoming call received' });
  } catch (error) {
    console.error('INCOMING CALL DELIVERY ACK ERROR:', error.message);
    return res.status(500).json({ message: 'Error acknowledging incoming call' });
  }
});

app.post('/api/calls/reject', async (req, res) => {
  try {
    const authHeader = req.headers.authorization || '';
    const token = authHeader.replace('Bearer ', '');

    if (!token) {
      return res.status(401).json({ message: 'Unauthorized' });
    }

    const jwt = require('jsonwebtoken');
    const decoded = jwt.verify(token, process.env.JWT_SECRET);

    const receiverId = decoded.id;
    const { callerId, callSessionId } = req.body;

    console.log('HTTP CALL REJECT:', {
      callerId,
      receiverId,
      callSessionId,
    });

    if (!callerId) {
      return res.status(400).json({ message: 'Caller id is required' });
    }

    const pendingSessionId = getPendingCallSessionId(callerId, receiverId);
    if (
      callSessionId &&
      pendingSessionId &&
      String(callSessionId) !== String(pendingSessionId)
    ) {
      console.log('HTTP CALL REJECT IGNORED STALE SESSION:', {
        callerId,
        receiverId,
        callSessionId,
        pendingSessionId,
      });
      return res.json({ message: 'Stale call ignored' });
    }

    io.to(`user_${callerId}`).emit('callRejected');
    // HTTP rejection is commonly produced by a background CallKit action,
    // where the device may not have an active socket. Broadcast to the whole
    // receiver room so foreground sibling devices close without waiting for FCM.
    io.to(`user_${receiverId}`).emit('callEnded', {
      callerId,
      from: receiverId,
      to: callerId,
      callSessionId: callSessionId || null,
      reason: 'rejected_on_other_device',
    });

    try {
      await deletePendingCall(receiverId, callerId);
      clearPendingCallTimeout(callerId, receiverId);
      clearPendingCallIceCandidates(callerId, receiverId);
      clearPendingCallSessionId(callerId, receiverId);
      await emitCallLogMessage({
        callerId,
        receiverId,
        actorId: receiverId,
        status: 'rejected',
      });
    } catch (error) {
      console.error('Delete pending HTTP rejected call error:', error.message);
    }

    // The rejecting device has already closed its own CallKit UI.  Every
    // other device of the receiver must receive the same cancellation too.
    await sendCallCancelPush(receiverId, callerId, { callSessionId });
    await sendCallCancelPush(callerId, callerId, { callSessionId });

    res.json({ message: 'Call rejected' });
  } catch (error) {
    res.status(500).json({
      message: 'Error rejecting call',
      error: error.message,
    });
  }
});

  io.on('connection', (socket) => {

    socket.on('getOnlineUsers', () => {
  socket.emit('onlineUsers', {
    users: getOnlineUserIds(),
  });
});

  socket.on('logoutUser', async (userId) => {
  const id = String(userId);

  onlineUsers.delete(id);
  foregroundSockets.delete(id);

  try {
    await pool.query(
      'UPDATE users SET last_seen = NOW() WHERE id = $1',
      [id]
    );
  } catch (error) {
    console.error('Update last_seen on logout error:', error.message);
  }

  io.emit('userOffline', {
    userId: id,
    lastSeen: new Date().toISOString(),
  });

  io.emit('onlineUsers', {
    users: getOnlineUserIds(),
  });
});

    console.log('Socket connected:', socket.id);

  socket.on('joinUser', async (userId) => {
  const id = String(userId);
  const roomName = `user_${id}`;

  if (socket.rooms.has(roomName)) {
    return;
  }

  socket.join(roomName);

  if (!onlineUsers.has(id)) {
    onlineUsers.set(id, new Set());
  }

  onlineUsers.get(id).add(socket.id);
  socket.userId = id;
  clearActiveCallDisconnectTimer(id);

  const activeCall = getActiveCallForUser(id);
  const otherActiveCallUserId = getOtherActiveCallUser(activeCall, id);

  if (otherActiveCallUserId) {
    if (
      activeCall?.answer &&
      activeCall.signalingVersion >= 2 &&
      String(activeCall.callerId) === id
    ) {
      sendStoredCallAnswer(activeCall, socket);
      console.log('STORED CALL ANSWER REPLAYED:', {
        to: id,
        callSessionId: activeCall.callSessionId,
      });
    }

    const replayedIceCandidates = replayStoredIceCandidates(
      socket,
      activeCall,
      id
    );
    if (replayedIceCandidates > 0) {
      console.log('ACTIVE CALL ICE CANDIDATES REPLAYED:', {
        to: id,
        count: replayedIceCandidates,
        callSessionId: activeCall.callSessionId,
      });
    }

    const reconnectPayload = {
      from: id,
      to: otherActiveCallUserId,
      reconnectedUserId: id,
      callerId: activeCall?.callerId,
      callSessionId: activeCall?.callSessionId,
    };

    io.to(`user_${otherActiveCallUserId}`).emit(
      'callReconnected',
      reconnectPayload
    );
    socket.emit('callReconnected', reconnectPayload);

    console.log('ACTIVE CALL USER RECONNECTED:', reconnectPayload);
  }

  socket.emit('onlineUsers', {
  users: getOnlineUserIds(),
});

  io.emit('onlineUsers', {
    users: getOnlineUserIds(),
  });

  try {
    const deliveredMessages = await markIncomingMessagesAsDelivered(id);

    deliveredMessages.forEach((message) => {
      io.to(`conversation_${message.conversation_id}`).emit('messagesDelivered', {
        conversationId: message.conversation_id,
        messageIds: [message.id],
      });
    });
  } catch (error) {
    console.error('Mark incoming delivered error:', error.message);
  }

  console.log(`Socket ${socket.id} joined user_${id}`);
});

  socket.on('appState', ({ foreground } = {}) => {
    const userId = socket.userId ? String(socket.userId) : null;
    const wasOnline = userId ? foregroundSockets.has(userId) : false;

    const isForeground = foreground === true;
    socket.data.isForeground = isForeground;
    setSocketForeground(socket, isForeground);

    const isOnline = userId ? foregroundSockets.has(userId) : false;

    if (userId && wasOnline !== isOnline) {
      if (isOnline) {
        io.emit('userOnline', { userId });
      } else {
        const lastSeen = new Date().toISOString();

        pool.query('UPDATE users SET last_seen = NOW() WHERE id = $1', [userId])
          .catch((error) => {
            console.error('Update last_seen on app state error:', error.message);
          });

        io.emit('userOffline', { userId, lastSeen });
      }

      io.emit('onlineUsers', { users: getOnlineUserIds() });
    }

    console.log('APP STATE:', {
      userId,
      socketId: socket.id,
      foreground: isForeground,
    });
  });

  socket.on('joinConversation', (conversationId) => {
    socket.join(`conversation_${conversationId}`);
    console.log(`Socket ${socket.id} joined conversation_${conversationId}`);
  });

  socket.on('leaveConversation', (conversationId) => {
    socket.leave(`conversation_${conversationId}`);
    console.log(`Socket ${socket.id} left conversation_${conversationId}`);
  });

  socket.on('typing', ({ conversationId, userId, displayName }) => {
    socket.to(`conversation_${conversationId}`).emit('typing', {
      conversationId,
      userId,
      displayName:
        typeof displayName === 'string'
          ? displayName.trim().slice(0, 80)
          : '',
    });
  });

  socket.on('stopTyping', ({ conversationId, userId }) => {
    socket.to(`conversation_${conversationId}`).emit('stopTyping', {
      conversationId,
      userId,
    });
  });

  socket.on('messageReaction', async ({ conversationId, messageId, reaction }, acknowledge) => {
    const userId = socket.userId;
    let reactionAcknowledged = false;

    if (!userId || !conversationId || !messageId) {
      if (typeof acknowledge === 'function') {
        acknowledge({ ok: false, error: 'invalid_reaction_request' });
      }
      return;
    }

    const normalizedReaction =
      typeof reaction === 'string' && reaction.trim() ? reaction.trim() : null;

    try {
      const reactions = await setMessageReaction({
        messageId: Number(messageId),
        userId: Number(userId),
        reaction: normalizedReaction,
      });

      const update = {
        conversationId: Number(conversationId),
        messageId: Number(messageId),
        userId: Number(userId),
        reaction: normalizedReaction,
        reactions,
      };

      // The direct acknowledgement guarantees that the device which changed
      // the reaction receives the authoritative state even if joining the
      // conversation room raced with the first tap.
      if (typeof acknowledge === 'function') {
        acknowledge({ ok: true, ...update });
        reactionAcknowledged = true;
      }
      io.to(`conversation_${conversationId}`).emit('messageReactionUpdated', update);

      const message = await getMessageById(Number(messageId), Number(userId));
      if (
        message &&
        Number(message.conversation_id) === Number(conversationId) &&
        Number(message.sender_id) !== Number(userId)
      ) {
        const actor = await getUserById(Number(userId));
        const recipientIsViewingChat = isUserViewingConversation(
          message.sender_id,
          conversationId
        );

        if (!recipientIsViewingChat) {
          await upsertMessageReactionNotification({
            conversationId: Number(conversationId),
            messageId: Number(messageId),
            recipientId: Number(message.sender_id),
            actorId: Number(userId),
            reaction: normalizedReaction,
          });

          io.to(`user_${message.sender_id}`).emit('reactionNotification', {
            conversationId: Number(conversationId),
          });
        }

        if (
          normalizedReaction &&
          !recipientIsViewingChat &&
          !(await isConversationNotificationsMuted(
            conversationId,
            message.sender_id
          ))
        ) {
          await sendReactionPush({
            recipientId: Number(message.sender_id),
            actor,
            conversationId: Number(conversationId),
            reaction: normalizedReaction,
            targetType: message.image
              ? 'photo'
              : message.video
              ? 'video'
              : message.audio
              ? 'voice'
              : message.file_mime?.startsWith('audio/')
              ? 'music'
              : message.file
              ? 'file'
              : 'message',
          });
        }
      }
    } catch (error) {
      console.error('MESSAGE REACTION ERROR:', error.message);
      if (typeof acknowledge === 'function' && !reactionAcknowledged) {
        acknowledge({ ok: false, error: 'message_reaction_failed' });
      }
    }
  });

socket.on('callUser', async ({
  to,
  offer,
  from,
  withVideo,
  callSessionId,
  signalingVersion,
}) => {
  console.log('CALL USER:', { from, to, withVideo });
  clearPendingCallIceCandidates(from, to);

  try {
    if (await areUsersBlocked(from, to)) {
      io.to(`user_${from}`).emit('callRejected', {
        from: to,
        to: from,
        reason: 'blocked',
      });
      return;
    }
    const [callerPendingCall, receiverPendingCall] = await Promise.all([
      getPendingCallForUser(from),
      getPendingCallForUser(to),
    ]);
    const blockingPendingCall = callerPendingCall || receiverPendingCall;
    const blockingActiveCall =
      getActiveCallForUser(from) || getActiveCallForUser(to);

    if (blockingPendingCall || blockingActiveCall) {
      console.log('CALL USER REJECTED, CALL ALREADY EXISTS:', {
        from,
        to,
        pendingCaller: blockingPendingCall?.caller_id,
        pendingReceiver: blockingPendingCall?.receiver_id,
        activeUsers: blockingActiveCall?.users,
      });

      io.to(`user_${from}`).emit('callRejected', {
        from: to,
        to: from,
        reason: 'busy',
      });

      return;
    }
  } catch (error) {
    console.error('Check pending call conflict error:', error.message);
  }

  let caller = null;

  try {
    const result = await pool.query(
      'SELECT id, username, avatar, display_name FROM users WHERE id = $1',
      [from]
    );

    caller = result.rows[0];
  } catch (error) {
    console.error('Get caller error:', error.message);
  }

  const incomingPayload = {
    from,
    offer,
    withVideo,
    caller: caller || {
      id: from,
      username: `User ${from}`,
    },
  };

  const pendingCall = await savePendingCall({
    callerId: from,
    receiverId: to,
    offer,
    withVideo,
  });
  const callCreatedAtMs = getPendingCallCreatedAtMs(pendingCall) || Date.now();
  const normalizedCallSessionId =
    callSessionId || `${from}:${to}:${callCreatedAtMs}`;

  setPendingCallSessionId(from, to, normalizedCallSessionId);
  pendingCallSignalingVersions.set(
    getPendingCallTimeoutKey(from, to),
    Number(signalingVersion) || 1
  );
  incomingPayload.callCreatedAtMs = callCreatedAtMs;
  incomingPayload.callSessionId = normalizedCallSessionId;

  schedulePendingCallTimeout({
    callerId: from,
    receiverId: to,
    createdAtMs: callCreatedAtMs,
  });

  io.to(`user_${to}`).emit('incomingCall', incomingPayload);
  io.to(socket.id).emit('callRegistered', {
    to,
    from,
    callCreatedAtMs,
    callSessionId: normalizedCallSessionId,
  });

  const targetRoom = io.sockets.adapter.rooms.get(`user_${to}`);
  const targetOnline = Boolean(targetRoom && targetRoom.size > 0);
  const targetForegroundSockets = getForegroundSocketIds(to);
  const targetForeground = targetForegroundSockets.length > 0;

  if (targetForeground) {
    console.log('SEND FCM CALL PUSH FALLBACK, USER FOREGROUND:', {
      to,
      sockets: targetForegroundSockets,
    });
  } else if (targetOnline) {
    console.log('SEND FCM CALL PUSH, USER ONLINE BUT BACKGROUND:', {
      to,
      sockets: Array.from(targetRoom),
    });
  }

  const incomingPushPayload = {
    receiverId: to,
    callerId: from,
    withVideo,
    callCreatedAtMs,
    callSessionId: normalizedCallSessionId,
    caller,
  };
  scheduleIncomingCallPushRetries(incomingPushPayload);

  try {
    await sendIncomingCallPush(incomingPushPayload);
  } catch (error) {
    console.error('FCM CALL PUSH ERROR:', error.message);
  }
});

socket.on('answerCall', async ({
  to,
  from,
  answer,
  answerId,
  callSessionId,
}) => {
  const actorId = from || socket.userId;
  let resolvedCallSessionId = callSessionId || null;
  let answeredOnThisDevice = false;
  let answeredCall = null;

  console.log('ANSWER CALL:', { from: actorId, to });

  if (actorId && to) {
    try {
      const pendingCall =
        (await getPendingCall(actorId, to)) ||
        (await getPendingCall(to, actorId));
      const pendingSessionId =
        getPendingCallSessionId(to, actorId) ||
        getPendingCallSessionId(actorId, to);
      resolvedCallSessionId = pendingSessionId || callSessionId || null;
      const resolvedSignalingVersion =
        pendingCallSignalingVersions.get(getPendingCallTimeoutKey(to, actorId)) ||
        pendingCallSignalingVersions.get(getPendingCallTimeoutKey(actorId, to)) ||
        1;

      if (
        callSessionId &&
        pendingSessionId &&
        String(callSessionId) !== String(pendingSessionId)
      ) {
        console.log('ANSWER CALL IGNORED STALE SESSION:', {
          from: actorId,
          to,
          callSessionId,
          pendingSessionId,
        });
        return;
      }

      const activeCall = getActiveCallForUser(actorId);
      const activePeerId = getOtherActiveCallUser(activeCall, actorId);
      if (
        activeCall &&
        String(activePeerId) === String(to) &&
        (!resolvedCallSessionId ||
          !activeCall.callSessionId ||
          String(resolvedCallSessionId) === String(activeCall.callSessionId))
      ) {
        if (answerId && activeCall.answerId === String(answerId)) {
          socket.emit('callAnswerRegistered', {
            to: actorId,
            from: to,
            answerId: activeCall.answerId,
            callSessionId: activeCall.callSessionId,
          });
          if (activeCall.signalingVersion >= 2) {
            sendStoredCallAnswer(activeCall);
          }
          console.log('DUPLICATE CALL ANSWER ACKNOWLEDGED:', {
            from: actorId,
            to,
            answerId,
            callSessionId: activeCall.callSessionId,
          });
          return;
        }

        console.log('ANSWER CALL IGNORED: already answered on another device', {
          from: actorId,
          to,
          callSessionId: resolvedCallSessionId,
        });
        socket.emit('callAnsweredOnOtherDevice', {
          from: actorId,
          to,
          callSessionId: activeCall.callSessionId || resolvedCallSessionId,
        });
        return;
      }

      answeredCall = setActiveCall(
        actorId,
        to,
        pendingCall?.with_video,
        resolvedCallSessionId,
        pendingCall?.caller_id || to,
        pendingCall?.receiver_id || actorId,
        resolvedSignalingVersion
      );
      if (answeredCall) {
        answeredCall.answer = answer;
        answeredCall.answerId = answerId ? String(answerId) : null;
      }
      clearIncomingCallDelivery(resolvedCallSessionId);
      await deletePendingCall(actorId, to);
      await deletePendingCall(to, actorId);
      clearPendingCallTimeout(to, actorId);
      clearPendingCallTimeout(actorId, to);
      clearPendingCallSessionId(to, actorId);
      clearPendingCallSessionId(actorId, to);
      answeredOnThisDevice = true;
    } catch (error) {
      console.error('Delete pending answered call error:', error.message);
    }
  }

  if (answeredOnThisDevice) {
    socket.emit('callAnswerRegistered', {
      to: actorId,
      from: to,
      answerId: answeredCall?.answerId,
      callSessionId: answeredCall?.callSessionId,
    });
    sendStoredCallAnswer(answeredCall);
    if (answeredCall?.signalingVersion >= 2) {
      scheduleCallAnswerDelivery(answeredCall);
    }

    const answeredElsewhere = {
      from: actorId,
      to,
      // `to` is the original caller.  Other receiver devices use this to
      // match and close their incoming CallKit session.
      callerId: to,
      callSessionId: resolvedCallSessionId,
    };

    // The accepted socket stays in the call. Every other device of the
    // receiver must immediately close its incoming-call UI and ringtone.
    socket.to(`user_${actorId}`).emit(
      'callAnsweredOnOtherDevice',
      answeredElsewhere
    );
    await sendCallCancelPush(actorId, to, {
      callSessionId: resolvedCallSessionId,
      reason: 'answered_elsewhere',
    });
  }
});

socket.on('callAnswerReceived', ({ to, from, callSessionId }) => {
  const actorId = from || socket.userId;
  const activeCall = actorId ? getActiveCallForUser(actorId) : null;
  const otherUserId = getOtherActiveCallUser(activeCall, actorId);

  if (
    !activeCall ||
    String(activeCall.callerId) !== String(actorId) ||
    String(otherUserId) !== String(to) ||
    (callSessionId &&
      activeCall.callSessionId &&
      String(callSessionId) !== String(activeCall.callSessionId))
  ) {
    console.log('CALL ANSWER ACK IGNORED:', {
      from: actorId,
      to,
      callSessionId,
      activeCallSessionId: activeCall?.callSessionId,
    });
    return;
  }

  const state = callAnswerDeliveryStates.get(String(activeCall.callSessionId));
  if (state) state.acknowledged = true;
  clearCallAnswerDelivery(activeCall.callSessionId);
  const replayedIceCandidates = replayStoredIceCandidates(
    socket,
    activeCall,
    actorId
  );

  console.log('CALL ANSWER ACKNOWLEDGED:', {
    from: actorId,
    to,
    callSessionId: activeCall.callSessionId,
    replayedIceCandidates,
  });
});

socket.on('callConnected', ({ to, from, callSessionId }) => {
  const actorId = from || socket.userId;
  const activeCall = actorId ? getActiveCallForUser(actorId) : null;
  const otherUserId = getOtherActiveCallUser(activeCall, actorId);

  if (
    !activeCall ||
    String(otherUserId) !== String(to) ||
    (callSessionId &&
      activeCall.callSessionId &&
      String(callSessionId) !== String(activeCall.callSessionId))
  ) {
    return;
  }

  activeCall.connectedUsers.add(String(actorId));
  if (String(activeCall.callerId) === String(actorId)) {
    clearCallAnswerDelivery(activeCall.callSessionId);
  }

  console.log('WEBRTC CALL CONNECTED:', {
    from: actorId,
    to,
    callSessionId: activeCall.callSessionId,
    connectedUsers: Array.from(activeCall.connectedUsers),
  });
});

socket.on('rejectCall', async ({ to, from, callSessionId }) => {
  console.log('REJECT CALL:', { from, to });

  if (from && to && callSessionId) {
    const pendingSessionId =
      getPendingCallSessionId(to, from) || getPendingCallSessionId(from, to);

    if (pendingSessionId && String(callSessionId) !== String(pendingSessionId)) {
      console.log('REJECT CALL IGNORED STALE SESSION:', {
        from,
        to,
        callSessionId,
        pendingSessionId,
      });
      return;
    }
  }

    if (from) {
      // A receiver can be ringing on several devices.  Do not rely only on
      // FCM here: foreground clients must also close immediately over Socket.IO.
      socket.to(`user_${from}`).emit('callHandledOnOtherDevice', {
        callerId: to,
        callSessionId: callSessionId || null,
      });
      socket.to(`user_${from}`).emit('callEnded', {
        callerId: to,
        from,
        to,
        callSessionId: callSessionId || null,
        reason: 'rejected_on_other_device',
      });
    }

    io.to(`user_${to}`).emit('callRejected');

  if (from && to) {
    try {
      await deletePendingCall(from, to);
      clearPendingCallTimeout(to, from);
      clearPendingCallIceCandidates(to, from);
      clearPendingCallSessionId(to, from);
      await emitCallLogMessage({
        callerId: to,
        receiverId: from,
        actorId: from,
        status: 'rejected',
      });
    } catch (error) {
      console.error('Delete pending rejected call error:', error.message);
    }
  }

  if (to && from) {
    // Notify every FCM token registered for the receiver, not the caller.
    // This is what closes CallKit on receiver devices which are backgrounded.
    await sendCallCancelPush(from, to, { callSessionId });
  }
});

socket.on('acceptCallOnDevice', ({ from, to, callSessionId }) => {
  if (from) {
    socket.to(`user_${from}`).emit('callHandledOnOtherDevice');
    socket.to(`user_${from}`).emit('callAnsweredOnOtherDevice', {
      from,
      to,
      callSessionId: callSessionId || null,
    });
  }
});

socket.on('iceCandidate', ({ to, candidate, from, callSessionId }) => {
  const actorId = from || socket.userId;
  const activeCall = actorId ? getActiveCallForUser(actorId) : null;
  const activeOtherUserId = getOtherActiveCallUser(activeCall, actorId);
  const pendingSessionId = actorId && to
    ? getPendingCallSessionId(actorId, to) ||
      getPendingCallSessionId(to, actorId)
    : null;
  const expectedSessionId =
    activeCall && String(activeOtherUserId) === String(to)
      ? activeCall.callSessionId
      : pendingSessionId;

  if (
    callSessionId &&
    expectedSessionId &&
    String(callSessionId) !== String(expectedSessionId)
  ) {
    console.log('ICE CANDIDATE IGNORED STALE SESSION:', {
      from: actorId,
      to,
      callSessionId,
      expectedSessionId,
    });
    return;
  }

  if (actorId && to && candidate) {
    const stored = storePendingCallIceCandidate(actorId, to, candidate);
    if (stored) {
      console.log('STORED PENDING ICE CANDIDATE:', { from: actorId, to });
    }
  }

  io.to(`user_${to}`).emit('iceCandidate', {
    candidate,
    from: actorId,
    to,
    callSessionId: expectedSessionId || callSessionId,
  });
});

socket.on('restartIce', ({ to, from, offer, callSessionId }) => {
  const actorId = from || socket.userId;
  const activeCall = getActiveCallForUser(actorId);
  const otherUserId = getOtherActiveCallUser(activeCall, actorId);

  if (!actorId || !to || !offer || String(otherUserId) !== String(to)) {
    console.log('ICE RESTART OFFER IGNORED:', {
      from: actorId,
      to,
      hasOffer: Boolean(offer),
      activeOtherUserId: otherUserId,
      callSessionId,
    });
    return;
  }
  if (
    callSessionId &&
    activeCall?.callSessionId &&
    String(callSessionId) !== String(activeCall.callSessionId)
  ) {
    return;
  }

  io.to(`user_${to}`).emit('iceRestartOffer', {
    from: actorId,
    to,
    offer,
    callSessionId: activeCall?.callSessionId || callSessionId,
  });
  console.log('ICE RESTART OFFER FORWARDED:', {
    from: actorId,
    to,
    callSessionId: activeCall?.callSessionId || callSessionId,
  });
});

socket.on('answerIceRestart', ({ to, from, answer, callSessionId }) => {
  const actorId = from || socket.userId;
  const activeCall = getActiveCallForUser(actorId);
  const otherUserId = getOtherActiveCallUser(activeCall, actorId);

  if (!actorId || !to || !answer || String(otherUserId) !== String(to)) {
    console.log('ICE RESTART ANSWER IGNORED:', {
      from: actorId,
      to,
      hasAnswer: Boolean(answer),
      activeOtherUserId: otherUserId,
      callSessionId,
    });
    return;
  }
  if (
    callSessionId &&
    activeCall?.callSessionId &&
    String(callSessionId) !== String(activeCall.callSessionId)
  ) {
    return;
  }

  io.to(`user_${to}`).emit('iceRestartAnswer', {
    from: actorId,
    to,
    answer,
    callSessionId: activeCall?.callSessionId || callSessionId,
  });
  console.log('ICE RESTART ANSWER FORWARDED:', {
    from: actorId,
    to,
    callSessionId: activeCall?.callSessionId || callSessionId,
  });
});

socket.on('endCall', async ({
  to,
  from,
  durationSeconds,
  withVideo,
  callSessionId,
}) => {
  const actorId = from || socket.userId;

  console.log('END CALL:', { from: actorId, to, callSessionId });

  if (actorId && to) {
    let pendingOutgoingCall = null;
    let pendingCall = null;
    let callWithVideo = Boolean(withVideo);
    let resolvedCallSessionId = callSessionId;

    try {
      pendingOutgoingCall = await getPendingCall(to, actorId);
      const pendingIncomingCall = await getPendingCall(actorId, to);
      pendingCall = pendingOutgoingCall || pendingIncomingCall;
      const activeCall = getActiveCallForUser(actorId);
      const pendingSessionId = pendingOutgoingCall
        ? getPendingCallSessionId(actorId, to)
        : pendingIncomingCall
        ? getPendingCallSessionId(to, actorId)
        : null;
      const activeOtherUserId = getOtherActiveCallUser(activeCall, actorId);
      const activeSessionId =
        activeCall && String(activeOtherUserId) === String(to)
          ? activeCall.callSessionId
          : null;
      const expectedSessionId = activeSessionId || pendingSessionId;
      resolvedCallSessionId = expectedSessionId || callSessionId;

      if (
        callSessionId &&
        expectedSessionId &&
        String(callSessionId) !== String(expectedSessionId)
      ) {
        console.log('END CALL IGNORED STALE SESSION:', {
          from: actorId,
          to,
          callSessionId,
          expectedSessionId,
        });
        return;
      }

      if (
        callSessionId &&
        !expectedSessionId &&
        !pendingCall &&
        !activeSessionId
      ) {
        console.log('END CALL IGNORED, NO MATCHING CALL:', {
          from: actorId,
          to,
          callSessionId,
        });
        return;
      }

      io.to(`user_${to}`).emit('callEnded', {
        from: actorId,
        to,
        callSessionId,
      });

      const callerId = pendingOutgoingCall
        ? actorId
        : pendingIncomingCall
        ? to
        : activeCall?.callerId || actorId;
      const receiverId = pendingOutgoingCall
        ? to
        : pendingIncomingCall
        ? actorId
        : activeCall?.receiverId || to;
      const callWasAnswered = !pendingCall;

      await deletePendingCall(to, actorId);
      await deletePendingCall(actorId, to);
      clearPendingCallTimeout(actorId, to);
      clearPendingCallTimeout(to, actorId);
      clearPendingCallIceCandidates(actorId, to);
      clearPendingCallIceCandidates(to, actorId);
      clearIncomingCallDelivery(resolvedCallSessionId);
      clearPendingCallSessionId(actorId, to);
      clearPendingCallSessionId(to, actorId);
      clearActiveCall(actorId, to);

      callWithVideo =
        typeof withVideo === 'boolean'
          ? withVideo
          : Boolean(pendingCall?.with_video);

      await emitCallLogMessage({
        callerId,
        receiverId,
        actorId,
        status: callWasAnswered ? 'ended' : 'canceled',
        durationSeconds,
        withVideo: callWithVideo,
      });
    } catch (error) {
      console.error('Delete pending ended call error:', error.message);
    }

    await sendCallCancelPush(to, actorId, {
      showMissedNotification: Boolean(pendingOutgoingCall),
      withVideo: callWithVideo,
      callSessionId: resolvedCallSessionId,
    });
  }
});

socket.on('disconnect', async () => {
  const userId = socket.userId;
  const wasForeground = Boolean(
    userId && foregroundSockets.get(String(userId))?.has(socket.id)
  );

  if (userId && onlineUsers.has(userId)) {
    onlineUsers.get(userId).delete(socket.id);
    setSocketForeground(socket, false);

    if (wasForeground && !foregroundSockets.has(String(userId))) {
      const lastSeen = new Date().toISOString();

      try {
        await pool.query(
          'UPDATE users SET last_seen = NOW() WHERE id = $1',
          [userId]
        );
      } catch (error) {
        console.error('Update last_seen on disconnect error:', error.message);
      }

      io.emit('userOffline', { userId, lastSeen });
      io.emit('onlineUsers', { users: getOnlineUserIds() });
    }

    if (onlineUsers.get(userId).size === 0) {
      setTimeout(async () => {
        if (onlineUsers.has(userId) && onlineUsers.get(userId).size > 0) {
          return;
        }

        onlineUsers.delete(userId);
        scheduleActiveCallDisconnect(userId);

      }, 2000);
    }
  }

  console.log('Socket disconnected:', socket.id);
});
  });

  app.get('/db-test', async (req, res) => {
    try {
      const result = await pool.query('SELECT NOW()');
      res.json({
        message: 'Database connected',
        time: result.rows[0],
      });
    } catch (error) {
      res.status(500).json({
        message: 'Database connection error',
        error: error.message,
      });
    }
  });

  const PORT = process.env.PORT || 5000;

  ensureMessageReactionsTable()
    .catch((error) => {
      console.error('Ensure message reactions table error:', error.message);
    })
    .finally(() => {
      server.listen(PORT, () => {
        console.log(`Server started on port ${PORT}`);
      });
    });
