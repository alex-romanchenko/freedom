import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/post_like_user_model.dart';
import '../screens/user_profile_screen.dart';
import '../services/friend_service.dart';
import '../services/post_service.dart';
import '../utils/identity_colors.dart';
import 'cached_media.dart';

Future<void> showPostLikesSheet(BuildContext context, int postId) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.84,
      child: _PostLikesSheet(postId: postId),
    ),
  );
}

class _PostLikesSheet extends StatefulWidget {
  final int postId;

  const _PostLikesSheet({required this.postId});

  @override
  State<_PostLikesSheet> createState() => _PostLikesSheetState();
}

class _PostLikesSheetState extends State<_PostLikesSheet> {
  static const _pageSize = 20;

  final PostService _postService = PostService();
  final FriendService _friendService = FriendService();
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  final List<PostLikeUserModel> _users = [];
  Timer? _searchDebounce;
  int? _currentUserId;
  bool _loading = false;
  bool _hasMore = true;
  bool _showSearch = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    _loadCurrentUser();
    _load(reset: true);
  }

  Future<void> _loadCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _currentUserId = int.tryParse(prefs.getString('userId') ?? '');
    });
  }

  void _handleScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 220) {
      _load();
    }

    final shouldShow = _scrollController.position.pixels < 12;
    if (shouldShow != _showSearch && mounted) {
      setState(() => _showSearch = shouldShow);
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading || (!reset && !_hasMore)) return;
    setState(() => _loading = true);

    try {
      final users = await _postService.getPostLikes(
        widget.postId,
        search: _query,
        limit: _pageSize,
        offset: reset ? 0 : _users.length,
      );
      if (!mounted) return;
      setState(() {
        if (reset) _users.clear();
        _users.addAll(users);
        _hasMore = users.length == _pageSize;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _search(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 320), () {
      _query = value.trim();
      _hasMore = true;
      _load(reset: true);
    });
  }

  Future<void> _toggleFollow(int index) async {
    final user = _users[index];
    try {
      if (user.isFollowing) {
        await _friendService.unfollowUser(user.id);
      } else {
        await _friendService.followUser(user.id);
      }
      if (!mounted) return;
      setState(() {
        _users[index] = user.copyWith(isFollowing: !user.isFollowing);
      });
    } catch (_) {}
  }

  void _openProfile(PostLikeUserModel user) {
    final navigator = Navigator.of(context, rootNavigator: true);
    navigator.pop();
    Future<void>.delayed(const Duration(milliseconds: 180), () {
      navigator.push(
        MaterialPageRoute(
          builder: (_) => UserProfileScreen(username: user.username),
        ),
      );
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Column(
      children: [
        const SizedBox(height: 9),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: colors.onSurfaceVariant.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              context.tr('liked_by'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: _showSearch
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: TextField(
                    controller: _searchController,
                    onChanged: _search,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: context.tr('search'),
                      prefixIcon: const Icon(Icons.search, size: 21),
                      filled: true,
                      fillColor: colors.surfaceContainerHighest,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderSide: BorderSide.none,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        Expanded(
          child: _users.isEmpty && !_loading
              ? Center(child: Text(context.tr('no_likes')))
              : ListView.builder(
                  controller: _scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(14, 2, 14, 20),
                  itemCount: _users.length + (_loading ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == _users.length) {
                      return const Padding(
                        padding: EdgeInsets.all(18),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final user = _users[index];
                    final avatarUrl = ApiConfig.fileUrl(user.avatar);

                    return InkWell(
                      onTap: () => _openProfile(user),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            CircleAvatar(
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
                                      (user.displayName.isNotEmpty
                                              ? user.displayName[0]
                                              : '?')
                                          .toUpperCase(),
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    user.username,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    user.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (user.id != _currentUserId) ...[
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 118,
                                child: user.isFollowing
                                    ? OutlinedButton(
                                        onPressed: () => _toggleFollow(index),
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                        ),
                                        child: Text(
                                          context.tr('followed'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      )
                                    : FilledButton(
                                        onPressed: () => _toggleFollow(index),
                                        style: FilledButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                        ),
                                        child: Text(
                                          context.tr('follow_action'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
