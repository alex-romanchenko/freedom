import 'package:flutter/material.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../services/safety_service.dart';
import '../utils/identity_colors.dart';
import '../widgets/cached_media.dart';
import 'user_profile_screen.dart';

class BlockedUsersScreen extends StatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  State<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends State<BlockedUsersScreen> {
  final SafetyService _service = SafetyService();
  late Future<List<BlockedUser>> _usersFuture;

  @override
  void initState() {
    super.initState();
    _usersFuture = _service.getBlockedUsers();
  }

  Future<void> _unblock(BlockedUser user) async {
    try {
      await _service.unblockUser(user.id);
      if (!mounted) return;
      setState(() {
        _usersFuture = _service.getBlockedUsers();
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('user_unblocked'))));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('unblock_failed'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('blocked_users')),
        centerTitle: true,
      ),
      body: FutureBuilder<List<BlockedUser>>(
        future: _usersFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text(context.tr('blocked_users_load_failed')));
          }
          final users = snapshot.data ?? const <BlockedUser>[];
          if (users.isEmpty) {
            return Center(child: Text(context.tr('no_blocked_users')));
          }
          return RefreshIndicator(
            onRefresh: () async {
              setState(() => _usersFuture = _service.getBlockedUsers());
              await _usersFuture;
            },
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: users.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, indent: 76, color: colors.outlineVariant),
              itemBuilder: (context, index) {
                final user = users[index];
                final avatarUrl = ApiConfig.fileUrl(user.avatar);
                return ListTile(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          UserProfileScreen(username: user.username),
                    ),
                  ),
                  leading: CircleAvatar(
                    radius: 25,
                    backgroundColor: IdentityColors.avatarBackground(
                      user.username.isNotEmpty
                          ? user.username
                          : user.id.toString(),
                    ),
                    foregroundColor: IdentityColors.avatarForeground,
                    backgroundImage: cachedImageProvider(avatarUrl),
                    child: avatarUrl.isEmpty
                        ? Text(
                            (user.displayName.isEmpty
                                    ? '?'
                                    : user.displayName[0])
                                .toUpperCase(),
                          )
                        : null,
                  ),
                  title: Text(
                    user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '@${user.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: OutlinedButton(
                    onPressed: () => _unblock(user),
                    child: Text(context.tr('unblock')),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
