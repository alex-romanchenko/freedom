import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/friend_model.dart';
import '../models/photo_model.dart';
import '../models/post_model.dart';
import '../models/conversation_model.dart';
import '../models/profile_model.dart';
import '../services/bottom_nav_visibility_service.dart';
import '../services/chat_service.dart';
import '../services/friend_service.dart';
import '../services/photo_service.dart';
import '../services/profile_service.dart';
import '../services/safety_service.dart';
import '../widgets/post_card.dart';
import '../widgets/profile_surface_style.dart';
import '../widgets/cached_media.dart';
import '../widgets/report_content_sheet.dart';
import '../utils/identity_colors.dart';
import 'chat_screen.dart';
import 'image_view_screen.dart';
import 'photo_details_screen.dart';
import 'photos_screen.dart';
import 'profile_screen.dart';
import 'user_friends_screen.dart';

class UserProfileScreen extends StatefulWidget {
  final String username;

  const UserProfileScreen({super.key, required this.username});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  final ProfileService _profileService = ProfileService();
  final FriendService _friendService = FriendService();
  final PhotoService _photoService = PhotoService();
  final ChatService _chatService = ChatService();
  final SafetyService _safetyService = SafetyService();

  ProfileModel? profile;

  List<PostModel> posts = [];
  List<FriendModel> friends = [];
  List<PhotoModel> photos = [];

  bool isLoading = true;
  bool isFollowing = false;
  String? error;
  String currentUsername = '';
  BlockStatus? blockStatus;
  late final bool _wasBottomNavigationVisible;

  @override
  void initState() {
    super.initState();
    _wasBottomNavigationVisible = BottomNavVisibilityService.visible.value;
    BottomNavVisibilityService.show();
    loadProfile();
  }

  @override
  void dispose() {
    if (_wasBottomNavigationVisible) {
      BottomNavVisibilityService.show();
    } else {
      BottomNavVisibilityService.hide();
    }
    super.dispose();
  }

  String formatDate(String? value) {
    if (value == null || value.isEmpty) return context.tr('not_specified');
    if (value.length >= 10) return value.substring(0, 10);
    return value;
  }

  Future<void> loadProfile() async {
    setState(() {
      isLoading = true;
      error = null;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      currentUsername = prefs.getString('username') ?? '';

      if (currentUsername.isNotEmpty && currentUsername == widget.username) {
        if (!mounted) return;

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const ProfileScreen()),
        );
        return;
      }

      final full = await _profileService.getFullUserProfile(widget.username);
      final loadedFriends = await _friendService.getUserFriends(
        widget.username,
      );
      final loadedPhotos = await _photoService.getUserPhotos(full.user.id);
      final loadedBlockStatus = await _safetyService.getBlockStatus(
        full.user.id,
      );

      if (!mounted) return;

      setState(() {
        profile = full.user;
        posts = full.posts;
        friends = loadedFriends.take(4).toList();
        photos = loadedPhotos.take(3).toList();
        isFollowing = full.user.isFollowing;
        blockStatus = loadedBlockStatus;
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = e.toString();
        isLoading = false;
      });
    }
  }

  Future<void> toggleFollow() async {
    final user = profile;
    if (user == null) return;

    try {
      if (isFollowing) {
        await _friendService.unfollowUser(user.id);
      } else {
        await _friendService.followUser(user.id);
      }

      setState(() {
        isFollowing = !isFollowing;
      });
    } catch (e) {
      showError(e.toString());
    }
  }

  Future<void> handleSafetyAction(String selected) async {
    final user = profile;
    if (user == null) return;
    final isBlockedByMe = blockStatus?.blockedByMe == true;
    final code = AppLanguage.instance.code;
    final block = context.tr(isBlockedByMe ? 'unblock' : 'block');
    final cancel = code == 'uk'
        ? 'Скасувати'
        : code == 'ru'
        ? 'Отмена'
        : 'Cancel';
    final description = context.tr(
      isBlockedByMe ? 'unblock_user_description' : 'block_user_description',
    );

    if (!mounted) return;
    if (selected == 'report') {
      await showReportContentSheet(
        context,
        entityType: 'user',
        entityId: user.id,
        reportedUserId: user.id,
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text(block),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: isBlockedByMe
                  ? Theme.of(context).colorScheme.primary
                  : Colors.red,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(block),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (isBlockedByMe) {
      await _safetyService.unblockUser(user.id);
    } else {
      await _safetyService.blockUser(user.id);
    }
    if (!mounted) return;
    setState(() {
      blockStatus = BlockStatus(
        blockedByMe: !isBlockedByMe,
        blockedMe: blockStatus?.blockedMe == true,
      );
      if (!isBlockedByMe) isFollowing = false;
    });
  }

  PopupMenuButton<String> safetyMenu() {
    final isBlockedByMe = blockStatus?.blockedByMe == true;
    final block = context.tr(isBlockedByMe ? 'unblock' : 'block');
    final report = switch (AppLanguage.instance.code) {
      'uk' => 'Поскаржитися',
      'ru' => 'Пожаловаться',
      _ => 'Report',
    };
    return PopupMenuButton<String>(
      color: Colors.white,
      surfaceTintColor: Colors.white,
      elevation: 10,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      icon: const Icon(Icons.more_vert, color: Colors.black87),
      onSelected: handleSafetyAction,
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'report',
          child: Row(
            children: [
              const Icon(Icons.flag_outlined, color: Colors.black87),
              const SizedBox(width: 12),
              Text(report),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'block',
          child: Row(
            children: [
              Icon(
                isBlockedByMe ? Icons.lock_open_outlined : Icons.block,
                color: isBlockedByMe ? Colors.black87 : Colors.red,
              ),
              const SizedBox(width: 12),
              Text(
                block,
                style: TextStyle(
                  color: isBlockedByMe ? Colors.black87 : Colors.red,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> openChat() async {
    final user = profile;
    if (user == null) return;

    try {
      final conversation = await _chatService.createConversation(user.id);

      if (!mounted) return;

      final chatConversation = ConversationModel(
        id: conversation.id,
        userId: conversation.userId ?? user.id,
        displayName: user.displayName ?? user.username,
        username: user.username,
        avatar: user.avatar,
        lastMessageText: conversation.lastMessageText,
        lastSeen: conversation.lastSeen,
        unreadCount: conversation.unreadCount,
        type: conversation.type,
      );

      await Navigator.push(
        context,
        ChatScreen.route(conversation: chatConversation),
      );

      BottomNavVisibilityService.show();
    } catch (e) {
      showError(e.toString());
    }
  }

  void openUserProfile(String? username) {
    if (username == null || username.isEmpty) return;

    if (username == currentUsername) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ProfileScreen()),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => UserProfileScreen(username: username)),
    );
  }

  void showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> openAvatar(ProfileModel user) async {
    if ((user.avatar ?? '').isEmpty) return;

    try {
      final avatarPhoto = await _photoService.getAvatarPhoto(user.id);

      if (!mounted) return;
      if (avatarPhoto != null) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PhotoDetailsScreen(photo: avatarPhoto),
          ),
        );
      } else {
        await Navigator.push(
          context,
          ImageViewScreen.route(
            ImageViewScreen(imageUrl: ApiConfig.fileUrl(user.avatar)),
          ),
        );
      }
    } catch (e) {
      showError(e.toString());
    }
  }

  Widget detail(String label, String? value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            TextSpan(
              text: value == null || value.isEmpty
                  ? context.tr('not_specified')
                  : value,
            ),
          ],
        ),
      ),
    );
  }

  Widget buildCover(ProfileModel user) {
    final headerUrl = ApiConfig.fileUrl(user.headerImage);

    return Container(
      height: 220,
      width: double.infinity,
      color: Colors.blue,
      child: headerUrl.isNotEmpty
          ? CachedAppImage(
              imageUrl: headerUrl,
              fit: BoxFit.cover,
              memCacheWidth: 1080,
            )
          : const Center(
              child: Text(
                'Freedom',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 42,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
    );
  }

  Widget buildAvatar(ProfileModel user) {
    final avatarUrl = ApiConfig.fileUrl(user.avatar);
    final identityKey = user.username;

    return GestureDetector(
      onTap: avatarUrl.isEmpty ? null : () => openAvatar(user),
      child: CircleAvatar(
        radius: 62,
        backgroundColor: IdentityColors.avatarBackground(identityKey),
        foregroundColor: IdentityColors.avatarForeground,
        backgroundImage: cachedImageProvider(avatarUrl, cacheSize: 384),
        child: avatarUrl.isEmpty
            ? Text(
                (user.displayName ?? user.username)
                    .substring(0, 1)
                    .toUpperCase(),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 42,
                  fontWeight: FontWeight.bold,
                ),
              )
            : null,
      ),
    );
  }

  Widget friendsBlock() {
    final user = profile;

    return ProfileSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('friends'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: user == null
                    ? null
                    : () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => UserFriendsScreen(
                              username: user.username,
                              isMyProfile: false,
                            ),
                          ),
                        );
                      },
                child: Text(context.tr('show_all')),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (friends.isEmpty)
            Text(context.tr('no_friends'))
          else
            SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: friends.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, index) {
                  final friend = friends[index];
                  final avatarUrl = ApiConfig.fileUrl(friend.avatar);
                  final identityKey =
                      friend.username ??
                      friend.displayName ??
                      friend.id.toString();

                  return GestureDetector(
                    onTap: () => openUserProfile(friend.username),
                    child: SizedBox(
                      width: 76,
                      child: Column(
                        children: [
                          CircleAvatar(
                            radius: 30,
                            backgroundColor: IdentityColors.avatarBackground(
                              identityKey,
                            ),
                            foregroundColor: IdentityColors.avatarForeground,
                            backgroundImage: cachedImageProvider(avatarUrl),
                            child: avatarUrl.isEmpty
                                ? Text(
                                    (friend.displayName ??
                                            friend.username ??
                                            '?')[0]
                                        .toUpperCase(),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            friend.displayName ?? friend.username ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget photosBlock() {
    final user = profile;

    return ProfileSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('photos'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: user == null
                    ? null
                    : () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                PhotosScreen(userId: user.id, canManage: false),
                          ),
                        );
                      },
                child: Text(context.tr('show_all')),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (photos.isEmpty)
            Text(context.tr('no_photos'))
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: photos.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
              itemBuilder: (_, index) {
                final photo = photos[index];

                return GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PhotoDetailsScreen(
                          photo: photo,
                          canManage: false,
                          onChanged: loadProfile,
                        ),
                      ),
                    );
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: CachedAppImage(
                      imageUrl: ApiConfig.fileUrl(photo.image),
                      fit: BoxFit.cover,
                      memCacheWidth: 360,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget postsHeader() {
    return ProfileSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr('posts'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          if (posts.isEmpty) ...[
            const SizedBox(height: 12),
            Text(context.tr('no_posts')),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = profile;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          context.tr('profile'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        actions: [if (user != null) safetyMenu()],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? Center(child: Text(error!))
          : user == null
          ? Center(child: Text(context.tr('user_not_found')))
          : RefreshIndicator(
              onRefresh: loadProfile,
              child: ListView(
                children: [
                  buildCover(user),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Transform.translate(
                          offset: const Offset(0, -55),
                          child: buildAvatar(user),
                        ),
                        Transform.translate(
                          offset: const Offset(0, -38),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ProfileSectionCard(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      user.displayName ?? user.username,
                                      style: const TextStyle(
                                        fontSize: 26,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      '@${user.username}',
                                      style: const TextStyle(
                                        color: Colors.grey,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Container(
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                              boxShadow: profileActionShadows(
                                                context,
                                              ),
                                            ),
                                            child: OutlinedButton(
                                              onPressed: toggleFollow,
                                              style: OutlinedButton.styleFrom(
                                                backgroundColor:
                                                    profileActionBackground(
                                                      context,
                                                    ),
                                                foregroundColor:
                                                    profileActionForeground(
                                                      context,
                                                    ),
                                                side: BorderSide.none,
                                              ),
                                              child: Text(
                                                context.tr(
                                                  isFollowing
                                                      ? 'remove'
                                                      : 'add',
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Container(
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                              boxShadow: profileActionShadows(
                                                context,
                                              ),
                                            ),
                                            child: ElevatedButton(
                                              onPressed: openChat,
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor:
                                                    profileActionBackground(
                                                      context,
                                                    ),
                                                foregroundColor:
                                                    profileActionForeground(
                                                      context,
                                                    ),
                                                elevation: 0,
                                                shadowColor: Colors.transparent,
                                              ),
                                              child: Text(
                                                context.tr('message'),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 18),
                                    detail(
                                      context.tr('first_name'),
                                      user.firstName,
                                    ),
                                    detail(
                                      context.tr('last_name'),
                                      user.lastName,
                                    ),
                                    detail(
                                      context.tr('birthday'),
                                      formatDate(user.birthDate),
                                    ),
                                    detail(context.tr('city'), user.city),
                                    detail(context.tr('country'), user.country),
                                    detail(context.tr('gender'), user.gender),
                                  ],
                                ),
                              ),
                              friendsBlock(),
                              photosBlock(),
                              postsHeader(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (posts.isNotEmpty)
                    ...posts.map(
                      (post) => PostCard(
                        post: post,
                        canManage: false,
                        onChanged: loadProfile,
                      ),
                    ),
                  const SizedBox(height: 30),
                ],
              ),
            ),
    );
  }
}
