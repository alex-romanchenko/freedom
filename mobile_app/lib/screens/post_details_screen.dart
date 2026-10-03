import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/post_comment_model.dart';
import '../models/post_model.dart';
import '../services/post_service.dart';
import '../utils/identity_colors.dart';
import '../services/native_file_actions.dart';
import '../widgets/cached_media.dart';
import '../widgets/controlled_video_player.dart';
import '../widgets/report_content_sheet.dart';
import '../widgets/simple_emoji_picker.dart';
import 'image_view_screen.dart';
import 'user_profile_screen.dart';
import 'video_view_screen.dart';

class PostDetailsScreen extends StatefulWidget {
  final PostModel post;
  final bool canManage;
  final VoidCallback? onChanged;

  const PostDetailsScreen({
    super.key,
    required this.post,
    this.canManage = false,
    this.onChanged,
  });

  @override
  State<PostDetailsScreen> createState() => _PostDetailsScreenState();
}

class _PostDetailsScreenState extends State<PostDetailsScreen> {
  final PostService _postService = PostService();
  final TextEditingController _commentController = TextEditingController();
  final FocusNode _commentFocusNode = FocusNode();

  List<PostCommentModel> comments = [];
  late bool liked;
  late int likesCount;
  int? currentUserId;

  bool loadingComments = true;
  bool sendingComment = false;
  bool showEmojiPicker = false;
  PostCommentModel? replyingTo;

  @override
  void initState() {
    super.initState();
    liked = widget.post.isLiked;
    likesCount = widget.post.likesCount;
    loadCurrentUser();
    loadComments();
  }

  Future<void> loadCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    setState(() {
      currentUserId = int.tryParse(prefs.getString('userId') ?? '');
    });
  }

  @override
  void dispose() {
    _commentController.dispose();
    _commentFocusNode.dispose();
    super.dispose();
  }

  void insertEmoji(String emoji) {
    final value = _commentController.value;
    final selection = value.selection;
    final start = selection.start < 0 ? value.text.length : selection.start;
    final end = selection.end < 0 ? value.text.length : selection.end;
    final nextText = value.text.replaceRange(start, end, emoji);

    _commentController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  void showKeyboard() {
    setState(() {
      showEmojiPicker = false;
    });
    _commentFocusNode.requestFocus();
  }

  void toggleEmojiPicker() {
    if (showEmojiPicker) {
      showKeyboard();
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      showEmojiPicker = true;
    });
  }

  void startReply(PostCommentModel comment) {
    setState(() {
      replyingTo = comment;
      showEmojiPicker = false;
    });
    _commentFocusNode.requestFocus();
  }

  void cancelReply() => setState(() => replyingTo = null);

  Future<void> deleteComment(int commentId) async {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isDark ? const Color(0xff171717) : Colors.white,
        surfaceTintColor: isDark ? const Color(0xff171717) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          dialogContext.tr('delete_comment_title'),
          style: TextStyle(
            color: colors.onSurface,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(dialogContext.tr('delete_comment_message')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: colors.onSurface.withValues(alpha: 0.68),
            ),
            child: Text(dialogContext.tr('cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark
                  ? const Color(0xff2a1719)
                  : const Color(0xfffff1f2),
              foregroundColor: const Color(0xffdc2626),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            child: Text(dialogContext.tr('delete')),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (confirm != true) return;

    try {
      await _postService.deleteComment(commentId);
      if (!mounted) return;

      setState(() {
        comments.removeWhere((comment) => comment.id == commentId);
        if (replyingTo?.id == commentId) replyingTo = null;
      });

      widget.onChanged?.call();
    } catch (e) {
      showError(e.toString());
    }
  }

  Future<void> loadComments() async {
    setState(() {
      loadingComments = true;
    });

    try {
      final data = await _postService.getComments(widget.post.id);

      if (!mounted) return;

      setState(() {
        comments = data;
        loadingComments = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loadingComments = false;
      });

      showError(e.toString());
    }
  }

  Future<void> sharePost() async {
    final post = widget.post;
    final content = [
      if (post.text.trim().isNotEmpty) post.text.trim(),
      if (post.image?.isNotEmpty == true) ApiConfig.fileUrl(post.image),
      if (post.video?.isNotEmpty == true) ApiConfig.fileUrl(post.video),
    ].join('\n');
    if (content.isNotEmpty) await NativeFileActions.shareText(content);
  }

  Future<void> toggleLike() async {
    try {
      if (liked) {
        await _postService.unlikePost(widget.post.id);

        setState(() {
          liked = false;
          likesCount = likesCount > 0 ? likesCount - 1 : 0;
        });
      } else {
        await _postService.likePost(widget.post.id);

        setState(() {
          liked = true;
          likesCount++;
        });
      }

      widget.onChanged?.call();
    } catch (e) {
      showError(e.toString());
    }
  }

  Future<void> addComment() async {
    final rawText = _commentController.text.trim();
    if (rawText.isEmpty) return;

    setState(() {
      sendingComment = true;
    });

    try {
      await _postService.addComment(
        postId: widget.post.id,
        text: rawText,
        parentCommentId: replyingTo?.id,
      );

      _commentController.clear();
      if (mounted) setState(() => replyingTo = null);
      await loadComments();

      widget.onChanged?.call();
    } catch (e) {
      showError(e.toString());
    } finally {
      if (mounted) {
        setState(() {
          sendingComment = false;
        });
      }
    }
  }

  void openImage(String imageUrl) {
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(ImageViewScreen.route(ImageViewScreen(imageUrl: imageUrl)));
  }

  void openAuthor() {
    final username = widget.post.username;
    if (username == null || username.isEmpty) return;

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

  Widget avatar({
    required String? avatarPath,
    required String fallback,
    required String identityKey,
    double radius = 21,
  }) {
    final url = ApiConfig.fileUrl(avatarPath);

    return CircleAvatar(
      radius: radius,
      backgroundColor: IdentityColors.avatarBackground(identityKey),
      foregroundColor: IdentityColors.avatarForeground,
      backgroundImage: cachedImageProvider(url),
      child: url.isEmpty
          ? Text(fallback.isNotEmpty ? fallback[0].toUpperCase() : '?')
          : null,
    );
  }

  Widget commentTile(PostCommentModel comment) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.fromLTRB(comment.isReply ? 44 : 16, 9, 16, 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          avatar(
            avatarPath: comment.avatar,
            fallback: comment.displayName ?? comment.username ?? '?',
            identityKey: comment.username ?? comment.userId.toString(),
            radius: 19,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xff1c1c1c)
                    : const Color(0xfff3f4f6),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    comment.displayName ?? comment.username ?? 'Unknown',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (comment.isReply && comment.replyToName.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      '↩ ${comment.replyToName}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(comment.text),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => startReply(comment),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.only(top: 4),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(context.tr('reply')),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (comment.userId == currentUserId)
            IconButton(
              onPressed: () => deleteComment(comment.id),
              icon: const Icon(Icons.delete_outline, color: Colors.red),
            )
          else
            IconButton(
              tooltip: _reportCommentLabel,
              onPressed: () => showReportContentSheet(
                context,
                entityType: 'post_comment',
                entityId: comment.id,
                reportedUserId: comment.userId,
              ),
              icon: const Icon(Icons.flag_outlined),
            ),
        ],
      ),
    );
  }

  String get _reportCommentLabel => switch (AppLanguage.instance.code) {
    'uk' => 'Поскаржитися на коментар',
    'ru' => 'Пожаловаться на комментарий',
    _ => 'Report comment',
  };

  Widget commentInput() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (replyingTo != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.only(left: 14),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tr(
                        'replying_to',
                        values: {
                          'name':
                              replyingTo!.displayName ??
                              replyingTo!.username ??
                              '',
                        },
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    onPressed: cancelReply,
                    icon: const Icon(Icons.close, size: 19),
                  ),
                ],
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
              Expanded(
                child: TextField(
                  controller: _commentController,
                  focusNode: _commentFocusNode,
                  minLines: 1,
                  maxLines: 4,
                  onTap: () {
                    if (showEmojiPicker) {
                      setState(() {
                        showEmojiPicker = false;
                      });
                    }
                  },
                  decoration: InputDecoration(
                    hintText: context.tr('add_comment'),
                    filled: true,
                    fillColor: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xff1a1a1a)
                        : const Color(0xfff3f4f6),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: sendingComment ? null : addComment,
                icon: sendingComment
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
              ),
            ],
          ),
          if (showEmojiPicker) SimpleEmojiPicker(onEmojiSelected: insertEmoji),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final imageUrl = ApiConfig.fileUrl(post.image);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text(
          'Post',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
      ),
      body: RefreshIndicator(
        onRefresh: loadComments,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: openAuthor,
                child: Row(
                  children: [
                    avatar(
                      avatarPath: post.avatar,
                      fallback: post.displayName ?? post.username ?? '?',
                      identityKey:
                          post.username ?? post.userId?.toString() ?? 'post',
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            post.displayName ?? 'Unknown',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            '@${post.username ?? ''}',
                            style: const TextStyle(color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (post.text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                child: Text(
                  post.text,
                  style: const TextStyle(fontSize: 18, height: 1.35),
                ),
              ),

            if (post.image != null)
              GestureDetector(
                onTap: () => openImage(imageUrl),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: CachedAppImage(
                      imageUrl: imageUrl,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      memCacheWidth: 1080,
                    ),
                  ),
                ),
              ),

            if (post.video != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: AspectRatio(
                    aspectRatio: 3 / 4,
                    child: ControlledVideoPlayer(
                      videoUrl: ApiConfig.fileUrl(post.video),
                      loadPreviewFrame: true,
                      previewAspectRatio: 3 / 4,
                      onFullscreenAtPosition: (position, wasPlaying) {
                        Navigator.of(context, rootNavigator: true).push(
                          MaterialPageRoute(
                            builder: (_) => VideoViewScreen(
                              videoUrl: ApiConfig.fileUrl(post.video),
                              initialPosition: position,
                              autoplay: wasPlaying,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: toggleLike,
                    icon: Icon(
                      liked ? Icons.favorite : Icons.favorite_border,
                      color: liked
                          ? Colors.red
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                      size: 28,
                    ),
                  ),
                  Text(likesCount.toString()),
                  const SizedBox(width: 18),
                  Text(
                    context.tr(
                      'comments_count',
                      values: {'count': comments.length.toString()},
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    tooltip: context.tr('share'),
                    onPressed: sharePost,
                    icon: Icon(
                      Icons.share_outlined,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),

            const Divider(height: 1),

            if (loadingComments)
              const Padding(
                padding: EdgeInsets.all(22),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (comments.isEmpty)
              Padding(
                padding: const EdgeInsets.all(22),
                child: Center(child: Text(context.tr('no_comments'))),
              )
            else
              ...comments.map(commentTile),
            commentInput(),
          ],
        ),
      ),
    );
  }
}
