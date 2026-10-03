import 'package:flutter/material.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/friend_model.dart';
import '../utils/identity_colors.dart';
import 'cached_media.dart';

class PeopleRecommendations extends StatelessWidget {
  final List<FriendModel> users;
  final Future<void> Function(FriendModel user) onFollow;
  final Future<void> Function(FriendModel user) onDismiss;
  final void Function(FriendModel user) onOpenProfile;

  const PeopleRecommendations({
    super.key,
    required this.users,
    required this.onFollow,
    required this.onDismiss,
    required this.onOpenProfile,
  });

  @override
  Widget build(BuildContext context) {
    if (users.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(
              context.tr('suggested_for_you'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          SizedBox(
            height: 248,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              scrollDirection: Axis.horizontal,
              itemCount: users.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final user = users[index];
                final name = user.displayName ?? user.username ?? '—';
                final avatar = ApiConfig.fileUrl(user.avatar);
                final identity = user.username ?? '${user.id}';

                return Container(
                  width: 184,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xff151515) : colors.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xff1e1e1e)
                          : colors.outlineVariant.withValues(alpha: 0.55),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.42 : 0.09,
                        ),
                        blurRadius: isDark ? 18 : 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => onOpenProfile(user),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 18, 12, 12),
                          child: Column(
                            children: [
                              CircleAvatar(
                                radius: 45,
                                backgroundColor:
                                    IdentityColors.avatarBackground(identity),
                                foregroundImage: cachedImageProvider(
                                  avatar,
                                  cacheSize: 220,
                                ),
                                child: avatar.isEmpty
                                    ? Text(
                                        name.isEmpty
                                            ? '?'
                                            : name[0].toUpperCase(),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 30,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      )
                                    : null,
                              ),
                              const SizedBox(height: 11),
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 4),
                              SizedBox(
                                height: 34,
                                child: _recommendationReason(
                                  context,
                                  user,
                                  colors,
                                ),
                              ),
                              const Spacer(),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  onPressed: () => onFollow(user),
                                  child: Text(context.tr('add')),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: IconButton(
                          tooltip: context.tr('hide_tip'),
                          onPressed: () => onDismiss(user),
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _recommendationReason(
    BuildContext context,
    FriendModel user,
    ColorScheme colors,
  ) {
    final textStyle = TextStyle(
      color: colors.onSurface.withValues(alpha: 0.6),
      fontSize: 12,
    );
    if (user.mutualFriendsCount <= 0) {
      return Center(
        child: Text(
          '@${user.username ?? ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textStyle,
        ),
      );
    }

    final mutualFriends = user.mutualFriends.take(3).toList(growable: false);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (mutualFriends.isNotEmpty) ...[
          SizedBox(
            width: 22 + ((mutualFriends.length - 1) * 15),
            height: 24,
            child: Stack(
              children: [
                for (var index = 0; index < mutualFriends.length; index++)
                  Positioned(
                    left: index * 15,
                    child: _MutualFriendAvatar(friend: mutualFriends[index]),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            context.tr(
              'mutual_friends_count',
              values: {'count': '${user.mutualFriendsCount}'},
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textStyle,
          ),
        ),
      ],
    );
  }
}

class _MutualFriendAvatar extends StatelessWidget {
  final FriendModel friend;

  const _MutualFriendAvatar({required this.friend});

  @override
  Widget build(BuildContext context) {
    final identity = friend.username ?? '${friend.id}';
    final avatar = ApiConfig.fileUrl(friend.avatar);
    final name = friend.displayName ?? friend.username ?? '?';

    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: IdentityColors.avatarBackground(identity),
        border: Border.all(
          color: Theme.of(context).colorScheme.surface,
          width: 2,
        ),
        image: avatar.isEmpty
            ? null
            : DecorationImage(
                image: cachedMediaProvider(avatar, maxWidth: 64, maxHeight: 64),
                fit: BoxFit.cover,
              ),
      ),
      alignment: Alignment.center,
      child: avatar.isEmpty
          ? Text(
              name.isEmpty ? '?' : name[0].toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w800,
              ),
            )
          : null,
    );
  }
}
