import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/notification_model.dart';
import '../services/chat_service.dart';
import '../services/bottom_nav_visibility_service.dart';
import '../services/notification_service.dart';
import '../services/photo_service.dart';
import '../services/post_service.dart';
import '../services/socket_service.dart';
import '../services/main_tab_navigation_service.dart';
import '../utils/identity_colors.dart';
import '../widgets/cached_media.dart';
import '../widgets/global_audio_mini_player.dart';
import 'chat_screen.dart';
import 'photo_details_screen.dart';
import 'post_details_screen.dart';
import 'user_profile_screen.dart';

class NotificationsScreen extends StatefulWidget {
  final bool active;
  final ValueListenable<int>? activeTabNotifier;
  final VoidCallback? onNotificationsRead;
  final VoidCallback? onUnreadChanged;
  final bool returnWithNavigator;

  const NotificationsScreen({
    super.key,
    required this.active,
    this.activeTabNotifier,
    this.onNotificationsRead,
    this.onUnreadChanged,
    this.returnWithNavigator = false,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  static const limit = 20;

  final service = NotificationService();
  final socket = SocketService.instance;
  final scrollController = ScrollController();

  List<NotificationModel> notifications = [];
  int offset = 0;
  bool loading = false;
  bool hasMore = true;

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      loadNotifications(reset: true);
    }
    widget.activeTabNotifier?.addListener(handleActiveTabChanged);
    listenSocketEvents();
    scrollController.addListener(handleScroll);
  }

  @override
  void didUpdateWidget(covariant NotificationsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!oldWidget.active && widget.active) {
      loadNotifications(reset: true);
    }
  }

  @override
  void dispose() {
    widget.activeTabNotifier?.removeListener(handleActiveTabChanged);
    socket.unlisten('newLike', handleRealtimeNotification);
    socket.unlisten('newComment', handleRealtimeNotification);
    socket.unlisten('newFriendRequest', handleRealtimeNotification);
    socket.unlisten('newPost', handleRealtimeNotification);
    socket.unlisten('newFriendRequestAccepted', handleRealtimeNotification);
    socket.unlisten('groupAdded', handleRealtimeNotification);
    socket.unlisten('groupRemoved', handleRealtimeNotification);
    scrollController.dispose();
    super.dispose();
  }

  void handleActiveTabChanged() {
    if (widget.activeTabNotifier?.value == 3) {
      loadNotifications(reset: true);
    }
  }

  void listenSocketEvents() {
    socket.connect();
    socket.listen('newLike', handleRealtimeNotification);
    socket.listen('newComment', handleRealtimeNotification);
    socket.listen('newFriendRequest', handleRealtimeNotification);
    socket.listen('newPost', handleRealtimeNotification);
    socket.listen('newFriendRequestAccepted', handleRealtimeNotification);
    socket.listen('groupAdded', handleRealtimeNotification);
    socket.listen('groupRemoved', handleRealtimeNotification);
  }

  void handleRealtimeNotification(dynamic _) {
    if (widget.active) {
      loadNotifications(reset: true);
    }
  }

  void handleScroll() {
    if (!scrollController.hasClients || loading || !hasMore) return;

    final position = scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      loadNotifications();
    }
  }

  Future<void> loadNotifications({bool reset = false}) async {
    if (loading) return;

    setState(() {
      loading = true;
    });

    try {
      final currentOffset = reset ? 0 : offset;
      final items = await service.getNotifications(
        limit: limit,
        offset: currentOffset,
      );

      if (reset) {
        await service.markAllRead();
        widget.onNotificationsRead?.call();
      }

      if (!mounted) return;

      setState(() {
        notifications = reset ? items : [...notifications, ...items];
        offset = currentOffset + items.length;
        hasMore = items.length == limit;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> removeNotification(NotificationModel item) async {
    try {
      await service.deleteNotification(item.id);
      if (!mounted) return;
      setState(() {
        notifications.removeWhere((n) => n.id == item.id);
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  String notificationText(NotificationModel item) {
    switch (item.type) {
      case 'friend_request':
        return context.tr('notification_friend_request');
      case 'friend_request_accepted':
        return context.tr('notification_friend_accepted');
      case 'new_post':
        return context.tr(
          'notification_new_post',
          values: {'text': item.text ?? ''},
        );
      case 'like_post':
        return context.tr('notification_like_post');
      case 'like_photo':
        return context.tr('notification_like_photo');
      case 'comment_post':
        return context.tr(
          'notification_comment_post',
          values: {'text': item.text ?? ''},
        );
      case 'comment_photo':
        return context.tr(
          'notification_comment_photo',
          values: {'text': item.text ?? ''},
        );
      case 'group_added':
        return context.tr('notification_group_added');
      case 'group_removed':
        return context.tr('notification_group_removed');
      default:
        return context.tr('notification_default');
    }
  }

  String formatTime(DateTime date) {
    final diff = DateTime.now().difference(date);

    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Future<void> openNotification(NotificationModel item) async {
    if (item.type == 'friend_request' && item.username != null) {
      await openUser(item.username!);
      return;
    }

    if (item.entityType == 'conversation' && item.entityId != null) {
      await openGroupChat(item.entityId!);
      return;
    }

    if (item.entityType == 'post' && item.entityId != null) {
      await openPost(item.entityId!);
      return;
    }

    if (item.entityType == 'photo' && item.entityId != null) {
      await openPhoto(item.entityId!);
    }
  }

  Future<void> openUser(String username) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => UserProfileScreen(username: username)),
    );
    BottomNavVisibilityService.show();
  }

  Future<void> openGroupChat(int conversationId) async {
    try {
      final conversations = await ChatService().getConversations();
      final matches = conversations.where((item) => item.id == conversationId);

      if (matches.isEmpty) {
        showDeletedNotificationTarget();
        return;
      }

      final conversation = matches.first;

      if (!mounted) return;
      Navigator.push(
        context,
        ChatScreen.route(
          conversation: conversation,
          onMessagesRead: widget.onUnreadChanged,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showDeletedNotificationTarget();
    }
  }

  Future<void> openPost(int postId) async {
    try {
      final post = await PostService().getPost(postId);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PostDetailsScreen(post: post)),
      );
    } catch (e) {
      if (!mounted) return;
      showDeletedNotificationTarget();
    }
  }

  Future<void> openPhoto(int photoId) async {
    try {
      final photo = await PhotoService().getPhoto(photoId);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PhotoDetailsScreen(photo: photo)),
      );
    } catch (e) {
      if (!mounted) return;
      showDeletedNotificationTarget();
    }
  }

  void showDeletedNotificationTarget() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('notification_target_deleted'))),
    );
  }

  Widget avatar(NotificationModel item) {
    final isGroup = item.entityType == 'conversation';
    final image = isGroup ? item.groupAvatar : item.avatar;
    final name = isGroup ? item.groupName : item.displayName;
    final imageUrl = ApiConfig.fileUrl(image);
    final identityKey = isGroup
        ? item.groupName ?? item.entityId?.toString() ?? item.id.toString()
        : item.username ??
              item.displayName ??
              item.senderId?.toString() ??
              item.id.toString();
    final fallbackName = name ?? item.username ?? '?';

    return GestureDetector(
      onTap: () {
        if (isGroup && item.entityId != null) {
          openGroupChat(item.entityId!);
        } else if (item.username != null) {
          openUser(item.username!);
        }
      },
      child: CircleAvatar(
        radius: 24,
        backgroundColor: IdentityColors.avatarBackground(identityKey),
        foregroundColor: IdentityColors.avatarForeground,
        backgroundImage: cachedImageProvider(imageUrl),
        child: imageUrl.isEmpty
            ? Text(
                fallbackName.isEmpty ? '?' : fallbackName[0].toUpperCase(),
                style: const TextStyle(
                  color: IdentityColors.avatarForeground,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              )
            : null,
      ),
    );
  }

  Widget notificationTile(NotificationModel item) {
    final isGroup = item.entityType == 'conversation';
    final name = isGroup
        ? item.groupName ?? 'Group chat'
        : item.displayName ?? item.username ?? 'User';

    final colors = Theme.of(context).colorScheme;

    return Material(
      color: item.isRead
          ? colors.surface
          : Theme.of(context).brightness == Brightness.dark
          ? const Color(0xff1a1a1a)
          : const Color(0xffeff6ff),
      child: ListTile(
        leading: avatar(item),
        title: RichText(
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          text: TextSpan(
            style: TextStyle(color: colors.onSurface, fontSize: 14),
            children: [
              TextSpan(
                text: name,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              TextSpan(text: ' ${notificationText(item)}'),
            ],
          ),
        ),
        subtitle: Text(formatTime(item.createdAt)),
        trailing: IconButton(
          icon: const Icon(Icons.close, size: 20),
          onPressed: () => removeNotification(item),
        ),
        onTap: () => openNotification(item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.returnWithNavigator,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !widget.returnWithNavigator) {
          MainTabNavigationService.openHome();
        }
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: widget.returnWithNavigator
                ? () => Navigator.pop(context)
                : MainTabNavigationService.openHome,
          ),
          backgroundColor: Theme.of(context).colorScheme.surface,
          title: Text(
            context.tr('notifications'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          centerTitle: true,
        ),
        body: Column(
          children: [
            const GlobalAudioMiniPlayer(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => loadNotifications(reset: true),
                child: !widget.active && notifications.isEmpty
                    ? ListView(
                        children: [
                          const SizedBox(height: 220),
                          Center(child: Text(context.tr('notifications'))),
                        ],
                      )
                    : notifications.isEmpty && !loading
                    ? ListView(
                        children: [
                          const SizedBox(height: 220),
                          Center(child: Text(context.tr('no_notifications'))),
                        ],
                      )
                    : ListView.separated(
                        controller: scrollController,
                        itemCount: notifications.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(height: 4),
                        itemBuilder: (context, index) {
                          if (index == notifications.length) {
                            if (loading) {
                              return const Padding(
                                padding: EdgeInsets.all(18),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              );
                            }

                            if (!hasMore && notifications.isNotEmpty) {
                              return Padding(
                                padding: const EdgeInsets.all(18),
                                child: Center(
                                  child: Text(
                                    context.tr('no_more_notifications'),
                                  ),
                                ),
                              );
                            }

                            return const SizedBox(height: 18);
                          }

                          return notificationTile(notifications[index]);
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
