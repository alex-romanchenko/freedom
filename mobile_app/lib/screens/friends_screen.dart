import 'package:flutter/material.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/friend_model.dart';
import '../services/friend_service.dart';
import '../services/main_tab_navigation_service.dart';
import '../utils/identity_colors.dart';
import '../widgets/cached_media.dart';
import '../widgets/global_audio_mini_player.dart';
import 'user_profile_screen.dart';

class FriendsScreen extends StatefulWidget {
  static final ValueNotifier<int> resetSearchSignal = ValueNotifier<int>(0);

  const FriendsScreen({super.key});

  static void resetSearch() {
    resetSearchSignal.value++;
  }

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final FriendService _friendService = FriendService();
  final TextEditingController searchController = TextEditingController();

  int activeTab = 0;

  List<FriendModel> friends = [];
  List<FriendModel> requests = [];
  List<FriendModel> searchResults = [];

  bool isLoading = true;
  bool searching = false;
  bool searchSubmitted = false;
  String? error;

  @override
  void initState() {
    super.initState();
    FriendsScreen.resetSearchSignal.addListener(handleResetSearch);
    loadAll();
  }

  @override
  void dispose() {
    FriendsScreen.resetSearchSignal.removeListener(handleResetSearch);
    searchController.dispose();
    super.dispose();
  }

  Future<void> loadAll() async {
    setState(() {
      isLoading = true;
      error = null;
      clearSearch();
    });

    try {
      final results = await Future.wait([
        _friendService.getFriends(),
        _friendService.getIncomingRequests(),
      ]);
      final loadedFriends = results[0];
      final loadedRequests = results[1];

      if (!mounted) return;

      setState(() {
        friends = loadedFriends;
        requests = loadedRequests;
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

  int get newRequestsCount {
    return requests.where((item) => item.seenByFollowing == false).length;
  }

  Future<void> openRequestsTab() async {
    setState(() {
      activeTab = 1;
      clearSearch();
    });

    if (newRequestsCount == 0) return;

    try {
      await _friendService.markRequestsSeen();

      if (!mounted) return;

      setState(() {
        requests = requests
            .map(
              (user) => FriendModel(
                id: user.id,
                username: user.username,
                displayName: user.displayName,
                avatar: user.avatar,
                isFollowing: user.isFollowing,
                seenByFollowing: true,
              ),
            )
            .toList();
      });
    } catch (_) {}
  }

  void clearSearch() {
    searchController.clear();
    searchResults = [];
    searching = false;
    searchSubmitted = false;
  }

  void handleResetSearch() {
    if (!mounted) return;
    if (searchController.text.isEmpty && searchResults.isEmpty && !searching) {
      return;
    }

    setState(clearSearch);
  }

  Future<void> searchUsers() async {
    final query = searchController.text.trim();

    if (query.isEmpty) {
      setState(() {
        searchResults = [];
        searchSubmitted = false;
      });
      return;
    }

    setState(() {
      searching = true;
      searchSubmitted = true;
    });

    try {
      final results = await _friendService.searchUsers(query);

      if (!mounted) return;

      setState(() {
        searchResults = results;
        searchSubmitted = true;
      });
    } catch (e) {
      showError(e.toString());
    } finally {
      if (mounted) {
        setState(() {
          searching = false;
        });
      }
    }
  }

  Future<void> addFriend(FriendModel user) async {
    try {
      await _friendService.followUser(user.id);

      setState(() {
        requests.removeWhere((item) => item.id == user.id);
        searchResults = searchResults
            .map(
              (item) => item.id == user.id
                  ? FriendModel(
                      id: item.id,
                      username: item.username,
                      displayName: item.displayName,
                      avatar: item.avatar,
                      isFollowing: true,
                      seenByFollowing: item.seenByFollowing,
                    )
                  : item,
            )
            .toList();
      });

      await loadAll();
    } catch (e) {
      showError(e.toString());
    }
  }

  Future<void> removeFriend(FriendModel user) async {
    try {
      await _friendService.unfollowUser(user.id);

      setState(() {
        friends.removeWhere((item) => item.id == user.id);
        searchResults = searchResults
            .map(
              (item) => item.id == user.id
                  ? FriendModel(
                      id: item.id,
                      username: item.username,
                      displayName: item.displayName,
                      avatar: item.avatar,
                      isFollowing: false,
                      seenByFollowing: item.seenByFollowing,
                    )
                  : item,
            )
            .toList();
      });

      await loadAll();
    } catch (e) {
      showError(e.toString());
    }
  }

  Future<void> ignoreFriendRequest(FriendModel user) async {
    try {
      await _friendService.ignoreFriendRequest(user.id);

      if (!mounted) return;
      setState(() {
        requests.removeWhere((item) => item.id == user.id);
      });

      await loadAll();
    } catch (e) {
      showError(e.toString());
    }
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

  void showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget avatar(FriendModel user) {
    final avatarUrl = ApiConfig.fileUrl(user.avatar);
    final identityKey = user.username ?? user.displayName ?? user.id.toString();

    return CircleAvatar(
      radius: 28,
      backgroundColor: IdentityColors.avatarBackground(identityKey),
      foregroundColor: IdentityColors.avatarForeground,
      backgroundImage: cachedImageProvider(avatarUrl),
      child: avatarUrl.isEmpty
          ? Text(
              (user.displayName ?? user.username ?? '?')[0].toUpperCase(),
              style: const TextStyle(
                color: IdentityColors.avatarForeground,
                fontSize: 25,
                fontWeight: FontWeight.bold,
              ),
            )
          : null,
    );
  }

  Widget tabButton({
    required String label,
    required bool active,
    required VoidCallback onTap,
    int totalCount = 0,
    int newCount = 0,
  }) {
    final colors = Theme.of(context).colorScheme;
    final totalColor = colors.onSurface.withValues(alpha: 0.62);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                      color: active
                          ? colors.onSurface
                          : colors.onSurface.withValues(alpha: 0.58),
                    ),
                  ),
                  if (newCount > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xff22c55e),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$newCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ] else if (totalCount > 0) ...[
                    const SizedBox(width: 6),
                    Text(
                      '$totalCount',
                      style: TextStyle(
                        color: totalColor,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
              if (active)
                Positioned(
                  bottom: 0,
                  child: Container(
                    width: 46,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xff2563eb),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget tabs() {
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: Row(
        children: [
          tabButton(
            label: context.tr('friends'),
            active: activeTab == 0,
            totalCount: friends.length,
            onTap: () {
              setState(() {
                activeTab = 0;
                clearSearch();
              });
            },
          ),
          tabButton(
            label: context.tr('requests'),
            active: activeTab == 1,
            totalCount: requests.length,
            newCount: newRequestsCount,
            onTap: openRequestsTab,
          ),
        ],
      ),
    );
  }

  Widget userCard(FriendModel user, {required bool isRequest}) {
    final follows =
        user.isFollowing || friends.any((friend) => friend.id == user.id);
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (isRequest) {
      return Material(
        color: isDark ? colors.surface : Colors.transparent,
        child: InkWell(
          onTap: () => openUser(user),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: () => openUser(user),
                  child: avatar(user),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.displayName ?? 'Unknown',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '@${user.username ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 10),
                      Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _friendActionButton(
                              label: context.tr('add'),
                              onPressed: () => addFriend(user),
                              backgroundColor: isDark
                                  ? const Color(0xff1e1e1e)
                                  : const Color(0xfff3f4f6),
                              foregroundColor: const Color(0xff2563eb),
                              elevated: true,
                            ),
                            const SizedBox(width: 8),
                            _friendActionButton(
                              label: context.tr('ignore'),
                              onPressed: () => ignoreFriendRequest(user),
                              backgroundColor: isDark
                                  ? const Color(0xff251719)
                                  : const Color(0xfffff1f2),
                              foregroundColor: const Color(0xffdc2626),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: isDark ? colors.surface : Colors.transparent,
      child: ListTile(
        onTap: () => openUser(user),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        leading: GestureDetector(
          onTap: () => openUser(user),
          child: avatar(user),
        ),
        title: Text(
          user.displayName ?? 'Unknown',
          style: TextStyle(
            color: colors.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text('@${user.username ?? ''}'),
        trailing: !follows
            ? _friendActionButton(
                label: context.tr('add'),
                onPressed: () => addFriend(user),
                backgroundColor: isDark
                    ? const Color(0xff1e1e1e)
                    : const Color(0xfff3f4f6),
                foregroundColor: const Color(0xff2563eb),
                elevated: true,
              )
            : OutlinedButton(
                onPressed: () => removeFriend(user),
                style: OutlinedButton.styleFrom(
                  backgroundColor: isDark
                      ? const Color(0xff2a1719)
                      : const Color(0xfffff1f2),
                  foregroundColor: const Color(0xffdc2626),
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: Text(context.tr('remove')),
              ),
      ),
    );
  }

  Widget _friendActionButton({
    required String label,
    required VoidCallback onPressed,
    required Color backgroundColor,
    required Color foregroundColor,
    bool elevated = false,
  }) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        elevation: elevated ? 2 : 0,
        shadowColor: const Color(0x22000000),
        side: BorderSide.none,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      child: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }

  Widget searchBlock() {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: searchController,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => searchUsers(),
            onChanged: (_) {
              setState(() {
                if (searchSubmitted || searchResults.isNotEmpty) {
                  searchSubmitted = false;
                  searchResults = [];
                }
              });
            },
            decoration: InputDecoration(
              hintText: context.tr('find_friends'),
              filled: true,
              fillColor: isDark
                  ? const Color(0xff171717)
                  : const Color(0xfff1f3f5),
              prefixIcon: Icon(
                Icons.search,
                color: colors.onSurface.withValues(alpha: 0.58),
              ),
              suffixIcon: searching
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  : searchController.text.trim().isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        setState(() {
                          clearSearch();
                        });
                      },
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 13,
              ),
            ),
          ),
          if (searchResults.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...searchResults.map((user) => userCard(user, isRequest: false)),
            const SizedBox(height: 16),
          ],
          if (searchSubmitted &&
              !searching &&
              searchController.text.trim().isNotEmpty &&
              searchResults.isEmpty) ...[
            const SizedBox(height: 10),
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  context.tr('user_not_found'),
                  style: TextStyle(
                    color: colors.onSurface.withValues(alpha: 0.62),
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              context.tr('your_friends'),
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
          ),
        ],
      ),
    );
  }

  Widget friendsList() {
    return RefreshIndicator(
      onRefresh: loadAll,
      child: ListView.separated(
        itemCount: friends.isEmpty ? 2 : friends.length + 1,
        separatorBuilder: (_, index) {
          if (index == 0) return const SizedBox.shrink();
          return const SizedBox(height: 4);
        },
        itemBuilder: (_, index) {
          if (index == 0) return searchBlock();
          if (friends.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(30),
              child: Center(child: Text(context.tr('no_friends'))),
            );
          }
          return userCard(friends[index - 1], isRequest: false);
        },
      ),
    );
  }

  Widget requestsList() {
    if (requests.isEmpty) {
      return RefreshIndicator(
        onRefresh: loadAll,
        child: ListView(
          children: [
            const SizedBox(height: 140),
            Center(child: Text(context.tr('no_requests'))),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: loadAll,
      child: ListView.separated(
        itemCount: requests.length,
        separatorBuilder: (_, _) => const SizedBox(height: 4),
        itemBuilder: (_, index) {
          return userCard(requests[index], isRequest: true);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) MainTabNavigationService.openHome();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: MainTabNavigationService.openHome,
          ),
          title: tabs(),
          centerTitle: true,
          backgroundColor: Theme.of(context).colorScheme.surface,
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              const GlobalAudioMiniPlayer(),
              Expanded(
                child: isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : error != null
                    ? Center(child: Text(error!))
                    : activeTab == 0
                    ? friendsList()
                    : requestsList(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
