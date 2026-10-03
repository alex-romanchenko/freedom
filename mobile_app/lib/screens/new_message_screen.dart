import 'package:flutter/material.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/conversation_model.dart';
import '../models/friend_model.dart';
import '../services/chat_service.dart';
import '../services/friend_service.dart';
import '../services/socket_service.dart';
import '../utils/identity_colors.dart';
import '../widgets/cached_media.dart';
import 'chat_screen.dart';
import 'create_group_screen.dart';

class NewMessageScreen extends StatefulWidget {
  const NewMessageScreen({super.key});

  @override
  State<NewMessageScreen> createState() => _NewMessageScreenState();
}

class _NewMessageScreenState extends State<NewMessageScreen> {
  final _friendService = FriendService();
  final _chatService = ChatService();
  final _searchController = TextEditingController();
  final _socket = SocketService.instance;

  List<FriendModel> _friends = const [];
  Set<String> _onlineUsers = const {};
  bool _loading = true;
  int? _openingFriendId;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _socket.listen('onlineUsers', _handleOnlineUsers);
    final joinedUserId = _socket.joinedUserId;
    if (joinedUserId != null) _socket.joinUser(joinedUserId);
    _loadFriends();
  }

  Future<void> _loadFriends() async {
    try {
      final friends = await _friendService.getFriends();
      if (!mounted) return;
      setState(() {
        _friends = friends;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('no_friends'))));
    }
  }

  void _handleOnlineUsers(dynamic data) {
    final rawUsers = data is Map ? data['users'] : data;
    if (rawUsers is! List || !mounted) return;
    setState(() {
      _onlineUsers = rawUsers.map((id) => id.toString()).toSet();
    });
  }

  List<FriendModel> get _visibleFriends {
    final normalized = _query.trim().toLowerCase();
    final filtered = _friends.where((friend) {
      if (normalized.isEmpty) return true;
      return '${friend.displayName ?? ''} ${friend.username ?? ''}'
          .toLowerCase()
          .contains(normalized);
    }).toList();

    filtered.sort((left, right) {
      final leftOnline = _onlineUsers.contains(left.id.toString());
      final rightOnline = _onlineUsers.contains(right.id.toString());
      if (leftOnline != rightOnline) return leftOnline ? -1 : 1;

      final leftTime = left.lastSeen?.millisecondsSinceEpoch ?? 0;
      final rightTime = right.lastSeen?.millisecondsSinceEpoch ?? 0;
      if (leftTime != rightTime) return rightTime.compareTo(leftTime);

      final leftName = left.displayName ?? left.username ?? '';
      final rightName = right.displayName ?? right.username ?? '';
      return leftName.toLowerCase().compareTo(rightName.toLowerCase());
    });

    return filtered;
  }

  String _activityText(FriendModel friend) {
    if (_onlineUsers.contains(friend.id.toString())) {
      return context.tr('online');
    }
    final lastSeen = friend.lastSeen;
    if (lastSeen == null) return '@${friend.username ?? ''}';

    final now = DateTime.now();
    final isToday =
        now.year == lastSeen.year &&
        now.month == lastSeen.month &&
        now.day == lastSeen.day;
    final time = isToday
        ? '${lastSeen.hour.toString().padLeft(2, '0')}:${lastSeen.minute.toString().padLeft(2, '0')}'
        : '${lastSeen.day.toString().padLeft(2, '0')}.${lastSeen.month.toString().padLeft(2, '0')}.${lastSeen.year}';
    return context.tr('activity_at', values: {'time': time});
  }

  Future<void> _openFriend(FriendModel friend) async {
    if (_openingFriendId != null) return;
    setState(() => _openingFriendId = friend.id);

    try {
      final created = await _chatService.createConversation(friend.id);
      if (!mounted) return;

      final conversation = ConversationModel(
        id: created.id,
        userId: friend.id,
        displayName: friend.displayName ?? friend.username,
        username: friend.username,
        avatar: friend.avatar,
        lastSeen: friend.lastSeen,
        unreadCount: created.unreadCount,
      );

      await Navigator.of(
        context,
      ).push(ChatScreen.route(conversation: conversation));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('open_chat_failed'))));
    } finally {
      if (mounted) setState(() => _openingFriendId = null);
    }
  }

  Future<void> _openCreateGroup() async {
    final created = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const CreateGroupScreen()));
    if (created == true && mounted) Navigator.of(context).pop(true);
  }

  Widget _avatar(FriendModel friend) {
    final avatarUrl = ApiConfig.fileUrl(friend.avatar);
    final identityKey = friend.username ?? friend.id.toString();
    final name = friend.displayName ?? friend.username ?? '?';

    return CircleAvatar(
      radius: 27,
      backgroundColor: IdentityColors.avatarBackground(identityKey),
      foregroundColor: IdentityColors.avatarForeground,
      backgroundImage: cachedImageProvider(avatarUrl),
      child: avatarUrl.isEmpty
          ? Text(
              name.substring(0, 1).toUpperCase(),
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            )
          : null,
    );
  }

  @override
  void dispose() {
    _socket.unlisten('onlineUsers', _handleOnlineUsers);
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final friends = _visibleFriends;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          context.tr('new_message'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: context.tr('search_friends'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      ),
                filled: true,
                fillColor: isDark
                    ? const Color(0xff171717)
                    : const Color(0xfff1f3f5),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(18),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                leading: const CircleAvatar(
                  backgroundColor: Color(0xff2f80ed),
                  foregroundColor: Colors.white,
                  child: Icon(Icons.group_outlined),
                ),
                title: Text(
                  context.tr('new_group'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openCreateGroup,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                context.tr('activity_sorting'),
                style: const TextStyle(
                  color: Color(0xff2f80ed),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : friends.isEmpty
                ? Center(child: Text(context.tr('no_friends')))
                : RefreshIndicator(
                    onRefresh: _loadFriends,
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: friends.length,
                      itemBuilder: (context, index) {
                        final friend = friends[index];
                        final isOnline = _onlineUsers.contains(
                          friend.id.toString(),
                        );
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 4,
                          ),
                          leading: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              _avatar(friend),
                              if (isOnline)
                                Positioned(
                                  right: -1,
                                  bottom: -1,
                                  child: Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: const Color(0xff22c55e),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: colors.surface,
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          title: Text(
                            friend.displayName ?? friend.username ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            _activityText(friend),
                            style: TextStyle(
                              color: isOnline
                                  ? const Color(0xff22a06b)
                                  : colors.onSurface.withValues(alpha: 0.55),
                            ),
                          ),
                          trailing: _openingFriendId == friend.id
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : null,
                          onTap: () => _openFriend(friend),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
