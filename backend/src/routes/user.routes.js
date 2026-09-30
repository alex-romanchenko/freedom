const express = require('express');
const authMiddleware = require('../middleware/auth.middleware');
const { getMyProfile, updateMyProfile, updateMyLanguage, getUserProfile, searchUsersController, 
    updateMyAvatar, saveFcmTokenController, deleteFcmTokenController,
    updateMyHeaderImage, getWhoToFollow, dismissWhoToFollow,
    getFeedOnboarding, dismissFeedOnboarding, deleteMyAccount } = require('../controllers/user.controller');
const uploadAvatar = require('../middleware/uploadAvatar');
const uploadHeader = require('../middleware/uploadHeader');


const router = express.Router();
router.get('/me', authMiddleware, getMyProfile);
router.get('/who-to-follow', authMiddleware, getWhoToFollow);
router.delete('/who-to-follow/:userId', authMiddleware, dismissWhoToFollow);
router.get('/feed-onboarding', authMiddleware, getFeedOnboarding);
router.post('/feed-onboarding/:tipId/dismiss', authMiddleware, dismissFeedOnboarding);
router.get('/search', authMiddleware, searchUsersController);
router.get('/:username', authMiddleware, getUserProfile);
router.put('/me', authMiddleware, updateMyProfile);
router.delete('/me', authMiddleware, deleteMyAccount);
router.put('/me/language', authMiddleware, updateMyLanguage);
router.put('/me/avatar', authMiddleware, uploadAvatar.single('avatar'), updateMyAvatar);
router.put('/me/header', authMiddleware, uploadHeader.single('headerImage'), updateMyHeaderImage);
router.post(
  '/fcm-token',
  authMiddleware,
  saveFcmTokenController
);
router.delete(
  '/fcm-token',
  authMiddleware,
  deleteFcmTokenController
);
module.exports = router;
