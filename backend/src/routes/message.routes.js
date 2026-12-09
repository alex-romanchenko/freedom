const express = require('express');
const uploadMessageAudio = require('../middleware/uploadMessageAudio');
const authMiddleware = require('../middleware/auth.middleware');
const uploadMessageFile = require('../middleware/uploadMessageFile');
const uploadMessageImage = require('../middleware/uploadMessageImage');
const { 
  sendMessage, 
  sendGroupMessage,
  getConversations, 
  getMessages,
  getMessageRequest,
  updateMessageRequest,
  getImages,
  getAttachments,
  getNotificationSettings,
  updateNotificationSettings,
  searchUserMessages,
  markAsRead,
  getReadReceipts,
  markReactionsAsSeen,
  createConversation,
  deleteConversation,
  clearConversation,
  updateMessage,
  deleteMessage,
  forwardMessage,
} = require('../controllers/message.controller');

const router = express.Router();
const asyncRequest = (handler) => async (req, res) => {
  if (!/^\d+$/.test(req.params.conversationId) || Number(req.params.conversationId) > 2147483647) {
    return res.sendStatus(400);
  }
  try {
    return await handler(req, res);
  } catch (error) {
    console.error('Message request error:', error);
    return res.sendStatus(500);
  }
};
router.get('/:conversationId/request', authMiddleware, asyncRequest(getMessageRequest));
router.post('/:conversationId/request', authMiddleware, asyncRequest(updateMessageRequest));
router.post(
  '/audio/:userId',
  authMiddleware,
  uploadMessageAudio.single('audio'),
  sendMessage
);

router.post(
  '/group-audio/:conversationId',
  authMiddleware,
  uploadMessageAudio.single('audio'),
  sendGroupMessage
);
router.post(
  '/file/:userId',
  authMiddleware,
  uploadMessageFile.single('file'),
  sendMessage
);

router.post(
  '/group-file/:conversationId',
  authMiddleware,
  uploadMessageFile.single('file'),
  sendGroupMessage
);
router.get('/', authMiddleware, getConversations);
router.get('/search', authMiddleware, searchUserMessages);
router.get('/:conversationId/images', authMiddleware, getImages);
router.get('/:conversationId/attachments', authMiddleware, getAttachments);
router.get('/:conversationId/notifications', authMiddleware, getNotificationSettings);
router.patch('/:conversationId/notifications', authMiddleware, updateNotificationSettings);
router.post('/forward', authMiddleware, forwardMessage);
router.get('/message/:messageId/read-receipts', authMiddleware, getReadReceipts);
router.get('/:conversationId', authMiddleware, getMessages);
router.post('/conversations/:userId', authMiddleware, createConversation);
router.post('/:conversationId/read', authMiddleware, markAsRead);
router.post('/:conversationId/reactions/seen', authMiddleware, markReactionsAsSeen);
router.post(
  '/group/:conversationId',
  authMiddleware,
  uploadMessageImage.single('image'),
  sendGroupMessage
);
router.post(
  '/:userId',
  authMiddleware,
  uploadMessageImage.single('image'),
  sendMessage
);
router.delete(
  '/conversations/:conversationId/clear',
  authMiddleware,
  clearConversation
);
router.delete('/conversations/:conversationId', authMiddleware, deleteConversation);
router.put('/message/:messageId', authMiddleware, updateMessage);
router.delete('/message/:messageId', authMiddleware, deleteMessage);

module.exports = router;
