import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/photo_model.dart';
import '../models/post_comment_model.dart';
import '../services/bottom_nav_visibility_service.dart';
import '../services/photo_service.dart';
import '../utils/identity_colors.dart';
import '../widgets/cached_media.dart';
import '../widgets/report_content_sheet.dart';
import '../widgets/simple_emoji_picker.dart';
import 'image_view_screen.dart';

class PhotoDetailsScreen extends StatefulWidget {
  final PhotoModel photo;
  final bool canManage;
  final VoidCallback? onChanged;

  const PhotoDetailsScreen({
    super.key,
    required this.photo,
    this.canManage = false,
    this.onChanged,
  });

  @override
  State<PhotoDetailsScreen> createState() => _PhotoDetailsScreenState();
}

class _PhotoDetailsScreenState extends State<PhotoDetailsScreen> {
  final PhotoService _photoService = PhotoService();
  final TextEditingController _commentController = TextEditingController();
  final FocusNode _commentFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  late PhotoModel photo;
  late bool liked;
  late int likesCount;

  List<PostCommentModel> comments = [];

  bool loadingComments = true;
  bool sendingComment = false;
  bool showEmojiPicker = false;
  PostCommentModel? replyingTo;
  int? currentUserId;
  late final bool _wasBottomNavVisible;

  @override
  void initState() {
    super.initState();
    _wasBottomNavVisible = BottomNavVisibilityService.visible.value;
    BottomNavVisibilityService.hide();
    photo = widget.photo;
    liked = photo.isLiked;
    likesCount = photo.likesCount;
    _commentFocusNode.addListener(_handleCommentFocus);
    loadFreshPhoto();
    loadComments();
    _loadCurrentUserId();
  }

  Future<void> _loadCurrentUserId() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      currentUserId = int.tryParse(prefs.getString('userId') ?? '');
    });
  }

  @override
  void dispose() {
    if (_wasBottomNavVisible) {
      BottomNavVisibilityService.show();
    } else {
      BottomNavVisibilityService.hide();
    }
    _commentController.dispose();
    _commentFocusNode.removeListener(_handleCommentFocus);
    _commentFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleCommentFocus() {
    if (_commentFocusNode.hasFocus) _scrollCommentsIntoView();
  }

  void _scrollCommentsIntoView() {
    Future<void>.delayed(const Duration(milliseconds: 280), () {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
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

  void toggleEmojiPicker() {
    if (showEmojiPicker) {
      setState(() {
        showEmojiPicker = false;
      });
      _commentFocusNode.requestFocus();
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

  Future<void> loadFreshPhoto() async {
    try {
      final fresh = await _photoService.getPhoto(photo.id);

      if (!mounted) return;

      setState(() {
        photo = fresh;
        liked = fresh.isLiked;
        likesCount = fresh.likesCount;
      });
    } catch (_) {}
  }

  Future<void> loadComments() async {
    setState(() {
      loadingComments = true;
    });

    try {
      final data = await _photoService.getComments(photo.id);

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

  Future<void> toggleLike() async {
    try {
      if (liked) {
        await _photoService.unlikePhoto(photo.id);

        setState(() {
          liked = false;
          likesCount = likesCount > 0 ? likesCount - 1 : 0;
        });
      } else {
        await _photoService.likePhoto(photo.id);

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
    final text = _commentController.text.trim();

    if (text.isEmpty) return;

    setState(() {
      sendingComment = true;
    });

    try {
      await _photoService.addComment(
        photoId: photo.id,
        text: text,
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

  Future<void> deleteComment(int commentId) async {
    final confirm = await confirmDelete(
      title: context.tr('delete_comment_title'),
      message: context.tr('delete_comment_message'),
    );

    if (confirm != true) return;

    try {
      await _photoService.deleteComment(commentId);
      await loadComments();
      widget.onChanged?.call();
    } catch (e) {
      showError(e.toString());
    }
  }

  Future<void> deletePhoto() async {
    final confirm = await confirmDelete(
      title: context.tr('delete_photo_title'),
      message: context.tr('delete_photo_message'),
    );

    if (confirm != true) return;

    try {
      await _photoService.deletePhoto(photo.id);

      widget.onChanged?.call();

      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      showError(e.toString());
    }
  }

  Future<bool> confirmDelete({
    required String title,
    required String message,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xff171717) : Colors.white,
          surfaceTintColor: isDark ? const Color(0xff171717) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Text(
            title,
            style: TextStyle(
              color: colors.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
          content: Text(message),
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
        );
      },
    );

    return result == true;
  }

  void showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget commentTile(PostCommentModel comment) {
    final avatarUrl = ApiConfig.fileUrl(comment.avatar);
    final identityKey = comment.username ?? comment.userId.toString();
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.fromLTRB(comment.isReply ? 42 : 14, 8, 14, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: IdentityColors.avatarBackground(identityKey),
            foregroundColor: IdentityColors.avatarForeground,
            backgroundImage: cachedImageProvider(avatarUrl),
            child: avatarUrl.isEmpty
                ? Text(
                    (comment.displayName ?? comment.username ?? '?')[0]
                        .toUpperCase(),
                  )
                : null,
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
                        color: colors.primary,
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
                entityType: 'photo_comment',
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

  @override
  Widget build(BuildContext context) {
    final imageUrl = ApiConfig.fileUrl(photo.image);
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          context.tr('photo'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: colors.surface,
        actions: [
          if (widget.canManage && !photo.isAvatar)
            IconButton(
              onPressed: deletePhoto,
              icon: const Icon(Icons.delete_outline, color: Colors.red),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                await loadFreshPhoto();
                await loadComments();
              },
              child: ListView(
                controller: _scrollController,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.push(
                      context,
                      ImageViewScreen.route(
                        ImageViewScreen(imageUrl: imageUrl),
                      ),
                    ),
                    child: Container(
                      color: Colors.black,
                      width: double.infinity,
                      constraints: const BoxConstraints(
                        minHeight: 320,
                        maxHeight: 620,
                      ),
                      child: Center(
                        child: CachedAppImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.contain,
                          memCacheWidth: 1440,
                        ),
                      ),
                    ),
                  ),

                  if ((photo.description ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                      child: Text(photo.description!),
                    ),

                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: toggleLike,
                          icon: Icon(
                            liked ? Icons.favorite : Icons.favorite_border,
                            color: Colors.red,
                            size: 28,
                          ),
                        ),
                        Text(likesCount.toString()),
                        const SizedBox(width: 18),
                        Icon(
                          Icons.chat_bubble_outline_rounded,
                          color: colors.onSurfaceVariant,
                          size: 25,
                        ),
                        const SizedBox(width: 7),
                        Text(comments.length.toString()),
                      ],
                    ),
                  ),

                  Divider(
                    height: 1,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.08),
                  ),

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
                ],
              ),
            ),
          ),

          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(
                  top: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : const Color(0xffe5e7eb),
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (replyingTo != null)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.only(left: 14),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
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
                            _scrollCommentsIntoView();
                          },
                          decoration: InputDecoration(
                            hintText: context.tr('add_comment'),
                            filled: true,
                            fillColor: isDark
                                ? colors.surfaceContainerHighest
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
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.send),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (showEmojiPicker)
            SafeArea(
              top: false,
              child: SimpleEmojiPicker(onEmojiSelected: insertEmoji),
            ),
        ],
      ),
    );
  }
}
