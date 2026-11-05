import 'package:flutter/material.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/friend_model.dart';
import '../services/friend_service.dart';
import '../utils/identity_colors.dart';
import '../widgets/cached_media.dart';
import 'user_profile_screen.dart';

class UserFriendsScreen extends StatefulWidget {
  final String username;
  final bool isMyProfile;

  const UserFriendsScreen({
    super.key,
    required this.username,
    this.isMyProfile = false,
  });

  @override
  State<UserFriendsScreen> createState() => _UserFriendsScreenState();
}

class _UserFriendsScreenState extends State<UserFriendsScreen> {
  final FriendService _friendService = FriendService();

  List<FriendModel> friends = [];
  List<FriendModel> mutualFriends = [];
  bool mutualTab = false;
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    loadFriends();
  }

  Future<void> loadFriends() async {
    setState(() {
      loading = true;
      error = null;
    });

    try {
      final lists = widget.isMyProfile
          ? [await _friendService.getFriends()]
          : await Future.wait([
              _friendService.getUserFriends(widget.username),
              _friendService.getFriends(),
            ]);
      final data = lists.first;
      final ownIds = widget.isMyProfile
          ? <int>{}
          : lists[1].map((friend) => friend.id).toSet();

      if (!mounted) return;

      setState(() {
        friends = data;
        mutualFriends = data
            .where((friend) => ownIds.contains(friend.id))
            .toList();
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  Widget avatar(FriendModel user) {
    final avatarUrl = ApiConfig.fileUrl(user.avatar);
    final identityKey = user.username ?? user.id.toString();

    return CircleAvatar(
      radius: 28,
      backgroundColor: IdentityColors.avatarBackground(identityKey),
      foregroundColor: IdentityColors.avatarForeground,
      backgroundImage: cachedImageProvider(avatarUrl),
      child: avatarUrl.isEmpty
          ? Text((user.displayName ?? user.username ?? '?')[0].toUpperCase())
          : null,
    );
  }

  void openUser(FriendModel user) {
    if (user.username == null || user.username!.isEmpty) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(username: user.username!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final listedFriends = mutualTab ? mutualFriends : friends;

    return DefaultTabController(
      length: widget.isMyProfile ? 1 : 2,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          title: Text(
            widget.isMyProfile
                ? context.tr('your_friends')
                : context
                      .tr('friends_of_user')
                      .replaceAll('{username}', widget.username),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          centerTitle: true,
          backgroundColor: colors.surface,
          bottom: widget.isMyProfile
              ? null
              : TabBar(
                  onTap: (index) => setState(() => mutualTab = index == 1),
                  tabs: [
                    Tab(text: context.tr('friends')),
                    Tab(text: context.tr('mutual_friends')),
                  ],
                ),
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : error != null
            ? Center(child: Text(error!))
            : listedFriends.isEmpty
            ? Center(
                child: Text(
                  context.tr(mutualTab ? 'no_mutual_friends' : 'no_friends'),
                ),
              )
            : RefreshIndicator(
                onRefresh: loadFriends,
                child: ListView.separated(
                  itemCount: listedFriends.length,
                  separatorBuilder: (_, _) => Container(
                    height: 1,
                    margin: const EdgeInsets.only(left: 86),
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                  itemBuilder: (_, index) {
                    final friend = listedFriends[index];

                    return Material(
                      color: isDark ? colors.surface : Colors.transparent,
                      child: ListTile(
                        onTap: () => openUser(friend),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        leading: avatar(friend),
                        title: Text(
                          friend.displayName ?? 'Unknown',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text('@${friend.username ?? ''}'),
                        trailing: const Icon(Icons.chevron_right),
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }
}
