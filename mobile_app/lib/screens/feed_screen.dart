import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';

import '../models/post_model.dart';
import '../models/friend_model.dart';
import '../localization/app_localizations.dart';
import '../services/friend_service.dart';
import '../services/post_service.dart';
import '../services/socket_service.dart';
import '../widgets/gallery_picker_sheet.dart';
import '../widgets/global_audio_mini_player.dart';
import '../widgets/post_card.dart';
import '../widgets/simple_emoji_picker.dart';
import '../widgets/feed_onboarding_card.dart';
import '../widgets/people_recommendations.dart';
import 'user_profile_screen.dart';

class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  static Future<bool> Function()? _rootBackHandler;
  static VoidCallback? _resetRootBackHandler;

  static Future<bool> handleRootBack() async {
    return await _rootBackHandler?.call() ?? false;
  }

  static void resetRootBackConfirmation() => _resetRootBackHandler?.call();

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final PostService _postService = PostService();
  final FriendService _friendService = FriendService();
  final SocketService _socketService = SocketService.instance;
  final ImagePicker _picker = ImagePicker();
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _textController = TextEditingController();
  final FocusNode _textFocusNode = FocusNode();

  static const int limit = 20;

  String activeTab = 'following';
  List<PostModel> posts = [];
  List<FriendModel> recommendations = [];
  Set<String> dismissedTipIds = <String>{};

  static const List<FeedOnboardingTip> onboardingTips = [
    FeedOnboardingTip(
      id: 'find-friend',
      videoFileName: '01-find-friend.mp4',
      coverFileName: '01-find-friend-cover.png',
      titleKey: 'tip_find_friend_title',
      descriptionKey: 'tip_find_friend_description',
    ),
    FeedOnboardingTip(
      id: 'chat-background',
      videoFileName: '02-chat-background.mp4',
      coverFileName: '02-chat-background-cover.png',
      titleKey: 'tip_chat_background_title',
      descriptionKey: 'tip_chat_background_description',
    ),
    FeedOnboardingTip(
      id: 'app-background',
      videoFileName: '03-app-background.mp4',
      coverFileName: '03-app-background-cover.png',
      titleKey: 'tip_app_background_title',
      descriptionKey: 'tip_app_background_description',
    ),
    FeedOnboardingTip(
      id: 'music-player',
      videoFileName: '04-music-player.mp4',
      coverFileName: '04-music-player-cover.png',
      titleKey: 'tip_music_player_title',
      descriptionKey: 'tip_music_player_description',
    ),
  ];

  bool loading = false;
  bool creating = false;
  PostUploadCancel? postUploadCancel;
  bool hasMore = true;
  bool showEmojiPicker = false;
  int offset = 0;

  String? selectedFilePath;
  bool selectedIsVideo = false;
  DateTime? _lastRootBackAt;
  Future<void>? _scrollToTopFuture;

  @override
  void initState() {
    super.initState();
    FeedScreen._rootBackHandler = _handleRootBack;
    FeedScreen._resetRootBackHandler = () => _lastRootBackAt = null;
    loadPosts(reset: true);
    _loadDiscovery();
    _listenForNewPosts();

    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
              _scrollController.position.maxScrollExtent - 250 &&
          hasMore &&
          !loading) {
        loadPosts();
      }
    });
  }

  Future<void> _loadDiscovery() async {
    try {
      final results = await Future.wait([
        _friendService.getRecommendedUsers(limit: 20),
        _friendService.getDismissedFeedTips(),
      ]);
      if (!mounted) return;
      setState(() {
        recommendations = results[0] as List<FriendModel>;
        dismissedTipIds = results[1] as Set<String>;
      });
    } catch (_) {
      // The ordinary feed remains available if discovery cannot be loaded.
    }
  }

  Future<void> _dismissTip(
    FeedOnboardingTip tip, {
    required bool understood,
  }) async {
    setState(() => dismissedTipIds.add(tip.id));
    try {
      await _friendService.dismissFeedTip(tip.id, understood: understood);
    } catch (_) {
      if (mounted) setState(() => dismissedTipIds.remove(tip.id));
    }
  }

  Future<void> _dismissRecommendation(FriendModel user) async {
    setState(() => recommendations.removeWhere((item) => item.id == user.id));
    try {
      await _friendService.dismissRecommendation(user.id);
    } catch (_) {
      await _loadDiscovery();
    }
  }

  Future<void> _followRecommendation(FriendModel user) async {
    try {
      await _friendService.followUser(user.id);
      if (mounted) {
        setState(
          () => recommendations.removeWhere((item) => item.id == user.id),
        );
      }
    } catch (error) {
      showError(error.toString());
    }
  }

  void _openRecommendedProfile(FriendModel user) {
    final username = user.username;
    if (username == null || username.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => UserProfileScreen(username: username)),
    );
  }

  Widget _recommendationsBlock(String placement) {
    return PeopleRecommendations(
      key: ValueKey('recommendations-$placement'),
      users: recommendations,
      onFollow: _followRecommendation,
      onDismiss: _dismissRecommendation,
      onOpenProfile: _openRecommendedProfile,
    );
  }

  @override
  void dispose() {
    if (FeedScreen._rootBackHandler == _handleRootBack) {
      FeedScreen._rootBackHandler = null;
    }
    FeedScreen._resetRootBackHandler = null;
    _socketService.unlisten('newPost', _handleNewPost);
    _scrollController.dispose();
    _textController.dispose();
    _textFocusNode.dispose();
    super.dispose();
  }

  Future<bool> _handleRootBack() async {
    final now = DateTime.now();
    // Android can deliver another Back event while the list is still
    // animating. Let that event wait for the original animation instead of
    // starting a shorter animation from an intermediate offset.
    final ongoingScroll = _scrollToTopFuture;
    if (ongoingScroll != null) {
      await ongoingScroll;
      _lastRootBackAt = null;
      return true;
    }

    if (activeTab != 'following') {
      changeTab('following');
      await _scrollFeedToTop();
      _lastRootBackAt = null;
      return true;
    }

    if (_scrollController.hasClients && _scrollController.offset > 24) {
      _lastRootBackAt = null;
      await _scrollFeedToTop();
      return true;
    }

    final previousBack = _lastRootBackAt;
    if (previousBack != null &&
        now.difference(previousBack) < const Duration(seconds: 3)) {
      return false;
    }

    _lastRootBackAt = now;
    _showExitHint();
    return true;
  }

  Future<void> _scrollFeedToTop() {
    final existing = _scrollToTopFuture;
    if (existing != null) return existing;
    if (!_scrollController.hasClients || _scrollController.offset <= 0) {
      return Future.value();
    }

    late final Future<void> task;
    task = Future<void>(() async {
      try {
        final distance = _scrollController.offset.abs();
        final milliseconds = (280 + distance * 0.12).clamp(360, 700).round();
        await _scrollController.animateTo(
          0,
          duration: Duration(milliseconds: milliseconds),
          curve: Curves.easeOutCubic,
        );
        if (_scrollController.hasClients &&
            _scrollController.offset.abs() > 1) {
          _scrollController.jumpTo(0);
        }
      } finally {
        if (_scrollToTopFuture == task) _scrollToTopFuture = null;
      }
    });
    _scrollToTopFuture = task;
    return task;
  }

  void _showExitHint() {
    final colors = Theme.of(context).colorScheme;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          context.tr('press_back_again_to_exit'),
          style: TextStyle(color: colors.onInverseSurface),
        ),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        backgroundColor: colors.inverseSurface,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    );
  }

  Future<void> _listenForNewPosts() async {
    await _socketService.connect();
    if (!mounted) return;
    _socketService.listen('newPost', _handleNewPost);
  }

  void _handleNewPost(dynamic data) {
    if (!mounted || data is! Map) return;

    final rawPost = data['post'];
    if (rawPost is! Map) return;

    final post = PostModel.fromJson(Map<String, dynamic>.from(rawPost));
    if (post.id == 0 || posts.any((item) => item.id == post.id)) return;

    final isOwnPostEvent =
        data['ownerId']?.toString() == post.userId?.toString();
    if ((activeTab == 'following' && isOwnPostEvent) ||
        (activeTab != 'following' && !(activeTab == 'my' && isOwnPostEvent))) {
      return;
    }

    setState(() {
      posts.insert(0, post);
      offset += 1;
    });
  }

  Future<void> loadPosts({bool reset = false}) async {
    if (loading) return;

    setState(() {
      loading = true;
      if (reset) showEmojiPicker = false;
    });

    try {
      final currentOffset = reset ? 0 : offset;

      final data = activeTab == 'my'
          ? await _postService.getMyPosts(limit: limit, offset: currentOffset)
          : await _postService.getFollowingPosts(
              limit: limit,
              offset: currentOffset,
            );

      if (!mounted) return;

      setState(() {
        if (reset) {
          posts = data;
          offset = data.length;
        } else {
          final newPosts = data.where(
            (p) => !posts.any((old) => old.id == p.id),
          );
          posts.addAll(newPosts);
          offset += data.length;
        }

        hasMore = data.length == limit;
      });
    } catch (e) {
      if (!(postUploadCancel?.isCancelled ?? false)) {
        showError(e.toString());
      }
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> pickMedia() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (showEmojiPicker) {
      setState(() {
        showEmojiPicker = false;
      });
    }

    final result = await showModalBottomSheet<GalleryPickerResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const GalleryPickerSheet(maxSelection: 1),
    );

    if (!mounted || result == null) return;

    if (result.action == GalleryPickerAction.camera) {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 80,
      );

      if (!mounted || file == null) return;

      setState(() {
        selectedFilePath = file.path;
        selectedIsVideo = false;
      });
      return;
    }

    final media = result.media.isEmpty ? null : result.media.first;
    if (media == null) return;

    final path = media.path.toLowerCase();

    setState(() {
      selectedFilePath = media.path;
      selectedIsVideo =
          media.isVideo ||
          path.endsWith('.mp4') ||
          path.endsWith('.mov') ||
          path.endsWith('.webm') ||
          path.endsWith('.mkv') ||
          path.endsWith('.avi');
    });
  }

  Future<void> createPost() async {
    final text = _textController.text.trim();

    if (text.isEmpty && selectedFilePath == null) return;

    setState(() {
      creating = true;
      postUploadCancel = PostUploadCancel();
    });

    try {
      await _postService.createPost(
        text: text,
        filePath: selectedFilePath,
        isVideo: selectedIsVideo,
        cancelToken: postUploadCancel,
      );

      _textController.clear();
      FocusManager.instance.primaryFocus?.unfocus();

      setState(() {
        activeTab = 'my';
        posts = [];
        offset = 0;
        hasMore = true;
        selectedFilePath = null;
        selectedIsVideo = false;
        showEmojiPicker = false;
      });

      await loadPosts(reset: true);
      if (mounted) {
        await _scrollFeedToTop();
      }
    } catch (e) {
      showError(e.toString());
    } finally {
      if (mounted) {
        setState(() {
          creating = false;
          postUploadCancel = null;
        });
      }
    }
  }

  void changeTab(String tab) {
    if (activeTab == tab) return;

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      activeTab = tab;
      posts = [];
      offset = 0;
      hasMore = true;
      showEmojiPicker = false;
    });

    loadPosts(reset: true);
  }

  void insertEmoji(String emoji) {
    final value = _textController.value;
    final selection = value.selection;
    final start = selection.start < 0 ? value.text.length : selection.start;
    final end = selection.end < 0 ? value.text.length : selection.end;
    final nextText = value.text.replaceRange(start, end, emoji);

    _textController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  void toggleEmojiPicker() {
    if (showEmojiPicker) {
      setState(() {
        showEmojiPicker = false;
      });
      _textFocusNode.requestFocus();
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      showEmojiPicker = true;
    });
  }

  void hideInputs() {
    FocusScope.of(context).unfocus();
    if (showEmojiPicker) {
      setState(() {
        showEmojiPicker = false;
      });
    }
  }

  bool closeEmojiPickerIfOpen() {
    if (!showEmojiPicker) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      showEmojiPicker = false;
    });
    return true;
  }

  void showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget tabButton(String label, String tab) {
    final active = activeTab == tab;
    final colors = Theme.of(context).colorScheme;

    return Expanded(
      child: InkWell(
        onTap: () => changeTab(tab),
        child: SizedBox(
          height: 48,
          child: Stack(
            alignment: Alignment.center,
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
          tabButton(context.tr('my_posts'), 'my'),
          tabButton(context.tr('following'), 'following'),
        ],
      ),
    );
  }

  Widget composer() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.12),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          children: [
            TextField(
              controller: _textController,
              focusNode: _textFocusNode,
              maxLength: 280,
              maxLines: 3,
              onTap: () {
                if (showEmojiPicker) {
                  setState(() {
                    showEmojiPicker = false;
                  });
                }
              },
              decoration: InputDecoration(
                hintText: context.tr('what_happening'),
                border: InputBorder.none,
              ),
            ),
            if (selectedFilePath != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 16),
                  child: SizedBox(
                    width: 124,
                    height: 124,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: selectedIsVideo
                                ? const ColoredBox(
                                    color: Colors.black,
                                    child: Center(
                                      child: Icon(
                                        Icons.play_circle_fill,
                                        color: Colors.white,
                                        size: 38,
                                      ),
                                    ),
                                  )
                                : Image.file(
                                    File(selectedFilePath!),
                                    fit: BoxFit.cover,
                                  ),
                          ),
                        ),
                        if (creating)
                          Positioned.fill(
                            child: ColoredBox(
                              color: Colors.black38,
                              child: Center(
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    const SizedBox(
                                      width: 54,
                                      height: 54,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 4,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: context.tr('cancel'),
                                      onPressed: () =>
                                          postUploadCancel?.cancel(),
                                      icon: const Icon(
                                        Icons.close,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          top: -8,
                          right: -8,
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                selectedFilePath = null;
                                selectedIsVideo = false;
                              });
                            },
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.88)
                                    : const Color(0xff111827),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.22),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.close,
                                color: isDark
                                    ? const Color(0xff111827)
                                    : Colors.white,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Row(
              children: [
                IconButton(
                  onPressed: toggleEmojiPicker,
                  icon: Icon(
                    showEmojiPicker
                        ? Icons.keyboard_alt_outlined
                        : Icons.emoji_emotions_outlined,
                  ),
                ),
                IconButton(
                  onPressed: pickMedia,
                  icon: const Icon(Icons.image_outlined),
                ),
                const Spacer(),
                ElevatedButton(
                  onPressed: creating ? null : createPost,
                  child: creating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(context.tr('post')),
                ),
              ],
            ),
            if (showEmojiPicker)
              SimpleEmojiPicker(onEmojiSelected: insertEmoji),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final emptyText = activeTab == 'my'
        ? context.tr('no_posts')
        : context.tr('no_following_posts');
    final visibleTips = onboardingTips
        .where((tip) => !dismissedTipIds.contains(tip.id))
        .toList();
    final tutorialItems = <Widget>[];
    final postItems = <Widget>[];

    for (var index = 0; index < visibleTips.length; index++) {
      final tip = visibleTips[index];
      tutorialItems.add(
        FeedOnboardingCard(
          key: ValueKey('feed-tip-${tip.id}'),
          tip: tip,
          onDismiss: (understood) => _dismissTip(tip, understood: understood),
        ),
      );
      if (index == 1 && recommendations.isNotEmpty) {
        tutorialItems.add(_recommendationsBlock('after-tutorials'));
      }
    }

    if (visibleTips.length < 2 && recommendations.isNotEmpty) {
      tutorialItems.add(_recommendationsBlock('after-visible-tutorials'));
    }

    final firstRecommendationAfter = posts.length <= 1 ? posts.length : 2;
    for (var index = 0; index < posts.length; index++) {
      final post = posts[index];
      postItems.add(
        PostCard(
          key: ValueKey('post-${post.id}'),
          post: post,
          canManage: activeTab == 'my',
          onChanged: () => loadPosts(reset: true),
        ),
      );
      final shownPostCount = index + 1;
      final shouldInsertRecommendations =
          recommendations.isNotEmpty &&
          firstRecommendationAfter > 0 &&
          shownPostCount >= firstRecommendationAfter &&
          (shownPostCount - firstRecommendationAfter) % 10 == 0;
      if (shouldInsertRecommendations) {
        postItems.add(_recommendationsBlock('after-$shownPostCount-posts'));
      }
    }

    final discoveryItems = activeTab == 'my'
        ? <Widget>[...postItems, ...tutorialItems]
        : <Widget>[...tutorialItems, ...postItems];

    final showEmptyState = posts.isEmpty && !loading && discoveryItems.isEmpty;
    final showEndOfFeed = !hasMore && posts.isNotEmpty;
    final itemCount =
        1 +
        (showEmptyState ? 1 : discoveryItems.length) +
        (loading ? 1 : 0) +
        (showEndOfFeed ? 1 : 0);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: hideInputs,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              tabs(),
              const GlobalAudioMiniPlayer(),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    closeEmojiPickerIfOpen();
                    await Future.wait([
                      loadPosts(reset: true),
                      _loadDiscovery(),
                    ]);
                  },
                  child: NotificationListener<ScrollStartNotification>(
                    onNotification: (_) {
                      closeEmojiPickerIfOpen();
                      return false;
                    },
                    child: ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      controller: _scrollController,
                      scrollCacheExtent: const ScrollCacheExtent.pixels(800),
                      itemCount: itemCount,
                      itemBuilder: (context, index) {
                        if (index == 0) return composer();

                        var contentIndex = index - 1;

                        if (showEmptyState) {
                          if (contentIndex == 0) {
                            return Padding(
                              padding: const EdgeInsets.all(30),
                              child: Center(child: Text(emptyText)),
                            );
                          }
                          contentIndex--;
                        }

                        if (contentIndex < discoveryItems.length) {
                          return discoveryItems[contentIndex];
                        }

                        contentIndex -= discoveryItems.length;

                        if (loading && contentIndex == 0) {
                          return const Padding(
                            padding: EdgeInsets.all(22),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }

                        return Padding(
                          padding: const EdgeInsets.all(22),
                          child: Center(
                            child: Text(context.tr('no_more_posts')),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
