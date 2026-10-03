import 'package:flutter/material.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/post_model.dart';
import '../services/post_service.dart';
import '../services/native_file_actions.dart';
import '../utils/identity_colors.dart';
import '../screens/post_details_screen.dart';
import '../screens/image_view_screen.dart';
import '../screens/user_profile_screen.dart';
import '../screens/video_view_screen.dart';
import 'cached_media.dart';
import 'controlled_video_player.dart';
import 'pinch_zoom_preview.dart';
import 'post_likes_sheet.dart';
import 'report_content_sheet.dart';

class PostCard extends StatefulWidget {
  final PostModel post;
  final bool canManage;
  final VoidCallback? onChanged;

  const PostCard({
    super.key,
    required this.post,
    this.canManage = false,
    this.onChanged,
  });

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  final PostService _postService = PostService();

  late bool liked;
  late int likesCount;

  @override
  void initState() {
    super.initState();
    liked = widget.post.isLiked;
    likesCount = widget.post.likesCount;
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
    } catch (_) {}
  }

  void openPost() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PostDetailsScreen(
          post: widget.post,
          canManage: widget.canManage,
          onChanged: widget.onChanged,
        ),
      ),
    );
  }

  void openImage() {
    final image = widget.post.image;
    if (image == null || image.isEmpty) return;
    Navigator.of(context, rootNavigator: true).push(
      ImageViewScreen.route(
        ImageViewScreen(imageUrl: ApiConfig.fileUrl(image)),
      ),
    );
  }

  void openAuthor() {
    final username = widget.post.username;
    if (username == null || username.isEmpty) return;

    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => UserProfileScreen(username: username)),
    );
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

  Future<void> editPost() async {
    final controller = TextEditingController(text: widget.post.text);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('edit')),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 6,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('cancel')),
          ),
          FilledButton(
            onPressed: () async {
              await _postService.updatePost(
                postId: widget.post.id,
                text: controller.text.trim(),
              );
              if (dialogContext.mounted) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: Text(context.tr('save')),
          ),
        ],
      ),
    );
    // The dialog's exit animation can still rebuild its TextField after the
    // route future completes, so release the controller after that animation.
    Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose);
    if (saved == true) widget.onChanged?.call();
  }

  Future<void> deletePost() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
        final colors = Theme.of(dialogContext).colorScheme;

        return AlertDialog(
          backgroundColor: isDark ? const Color(0xff171717) : Colors.white,
          surfaceTintColor: isDark ? const Color(0xff171717) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Text(
            context.tr('delete'),
            style: TextStyle(
              color: colors.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurface.withValues(alpha: 0.68),
              ),
              child: Text(context.tr('cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: isDark
                    ? const Color(0xff2a1719)
                    : const Color(0xfffff1f2),
                foregroundColor: Colors.red,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.tr('delete')),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await _postService.deletePost(widget.post.id);
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final avatarUrl = ApiConfig.fileUrl(post.avatar);
    final identityKey = post.username ?? post.userId?.toString() ?? 'post';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: InkWell(
        onTap: openPost,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: openAuthor,
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: IdentityColors.avatarBackground(
                        identityKey,
                      ),
                      foregroundColor: IdentityColors.avatarForeground,
                      backgroundImage: cachedImageProvider(avatarUrl),
                      child: avatarUrl.isEmpty
                          ? Text((post.displayName ?? '?')[0].toUpperCase())
                          : null,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        post.displayName ?? 'Unknown',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (widget.canManage)
                      PopupMenuButton<String>(
                        tooltip: 'Post options',
                        color: colors.surface,
                        onSelected: (value) async {
                          if (value == 'edit') await editPost();
                          if (value == 'delete') await deletePost();
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'edit',
                            child: Row(
                              children: [
                                Icon(Icons.edit_outlined),
                                SizedBox(width: 10),
                                Text(context.tr('edit')),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xff2a1719)
                                    : const Color(0xfffff1f2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.delete_outline,
                                    color: Colors.red,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    context.tr('delete'),
                                    style: const TextStyle(color: Colors.red),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),

              if (post.text.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(post.text),
              ],

              if (post.image != null) ...[
                const SizedBox(height: 12),
                PinchZoomPreview(
                  imageUrl: ApiConfig.fileUrl(post.image),
                  onTap: openImage,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: CachedAppImage(
                      imageUrl: ApiConfig.fileUrl(post.image),
                      width: double.infinity,
                      memCacheWidth: 900,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ],

              if (post.video != null) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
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
              ],

              const SizedBox(height: 12),

              Row(
                children: [
                  IconButton(
                    onPressed: toggleLike,
                    icon: Icon(
                      liked ? Icons.favorite : Icons.favorite_border,
                      color: liked
                          ? Colors.red
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  InkWell(
                    onTap: likesCount > 0
                        ? () => showPostLikesSheet(context, post.id)
                        : null,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                      child: Text(likesCount.toString()),
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    onPressed: openPost,
                    icon: Icon(
                      Icons.chat_bubble_outline_rounded,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(widget.post.commentsCount.toString()),
                  const SizedBox(width: 12),
                  IconButton(
                    tooltip: context.tr('share'),
                    onPressed: sharePost,
                    icon: Icon(
                      Icons.share_outlined,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (!widget.canManage) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: _reportLabel,
                      icon: const Icon(Icons.flag_outlined, color: Colors.red),
                      onPressed: () => showReportContentSheet(
                        context,
                        entityType: 'post',
                        entityId: post.id,
                        reportedUserId: post.userId,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _reportLabel => switch (AppLanguage.instance.code) {
    'uk' => 'Поскаржитися',
    'ru' => 'Пожаловаться',
    _ => 'Report',
  };
}
