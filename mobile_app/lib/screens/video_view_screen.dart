import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';
import '../services/native_file_actions.dart';
import '../services/system_ui_service.dart';
import '../theme/app_theme_controller.dart';
import '../widgets/controlled_video_player.dart';

class VideoViewScreen extends StatefulWidget {
  final String videoUrl;
  final Duration initialPosition;
  final bool autoplay;
  final Future<void> Function()? onForward;
  final Future<bool> Function()? onDelete;
  final VoidCallback? onShowInChat;

  const VideoViewScreen({
    super.key,
    required this.videoUrl,
    this.initialPosition = Duration.zero,
    this.autoplay = true,
    this.onForward,
    this.onDelete,
    this.onShowInChat,
  });

  @override
  State<VideoViewScreen> createState() => _VideoViewScreenState();
}

class _VideoViewScreenState extends State<VideoViewScreen> {
  double dragOffsetY = 0;
  bool dragging = false;

  @override
  void initState() {
    super.initState();
    SystemUiService.applyMediaOverlay();
  }

  @override
  void dispose() {
    SystemUiService.applyTheme(isDark: AppThemeController.instance.darkMode);
    super.dispose();
  }

  void handleVerticalDragUpdate(DragUpdateDetails details) {
    final nextOffset = dragOffsetY + details.delta.dy;
    if (nextOffset <= 0 && dragOffsetY == 0) return;

    setState(() {
      dragging = true;
      dragOffsetY = nextOffset.clamp(0.0, 360.0);
    });
  }

  void handleVerticalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (dragOffsetY > 120 || velocity > 700) {
      Navigator.maybePop(context);
      return;
    }

    setState(() {
      dragging = false;
      dragOffsetY = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final backgroundOpacity = (1 - dragOffsetY / 300).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: backgroundOpacity),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          PopupMenuButton<String>(
            iconColor: Colors.white,
            color: Theme.of(context).colorScheme.surface,
            onSelected: (value) async {
              if (value == 'download') {
                NativeFileActions.downloadUrl(widget.videoUrl);
              }
              if (value == 'share') {
                NativeFileActions.shareText(widget.videoUrl);
              }
              if (value == 'forward') {
                Navigator.pop(context);
                await widget.onForward?.call();
                return;
              }
              if (value == 'chat') {
                Navigator.pop(context);
                widget.onShowInChat?.call();
              }
              if (value == 'delete' && await widget.onDelete?.call() == true) {
                if (mounted) Navigator.pop(context);
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'download',
                child: Row(
                  children: [
                    Icon(
                      Icons.download,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.white
                          : Colors.black87,
                    ),
                    const SizedBox(width: 12),
                    Text(context.tr('download')),
                  ],
                ),
              ),
              if (widget.onForward != null)
                PopupMenuItem(
                  value: 'forward',
                  child: Row(
                    children: [
                      Icon(
                        Icons.send_outlined,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Colors.black87,
                      ),
                      const SizedBox(width: 12),
                      Text(context.tr('forward')),
                    ],
                  ),
                ),
              if (widget.onShowInChat != null)
                PopupMenuItem(
                  value: 'chat',
                  child: Row(
                    children: [
                      Icon(
                        Icons.visibility_outlined,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Colors.black87,
                      ),
                      const SizedBox(width: 12),
                      Text(switch (AppLanguageScope.of(context).code) {
                        'uk' => 'Показати в чаті',
                        'ru' => 'Показать в чате',
                        _ => 'Show in chat',
                      }),
                    ],
                  ),
                ),
              PopupMenuItem(
                value: 'share',
                child: Row(
                  children: [
                    Icon(
                      Icons.share,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.white
                          : Colors.black87,
                    ),
                    const SizedBox(width: 12),
                    Text(context.tr('share')),
                  ],
                ),
              ),
              if (widget.onDelete != null)
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      const Icon(Icons.delete_outline, color: Colors.red),
                      const SizedBox(width: 12),
                      Text(
                        context.tr('delete'),
                        style: const TextStyle(color: Colors.red),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragUpdate: handleVerticalDragUpdate,
        onVerticalDragEnd: handleVerticalDragEnd,
        child: AnimatedContainer(
          duration: dragging
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, dragOffsetY, 0),
          child: Center(
            child: ControlledVideoPlayer(
              videoUrl: widget.videoUrl,
              autoplay: widget.autoplay,
              fullscreen: true,
              initialPosition: widget.initialPosition,
            ),
          ),
        ),
      ),
    );
  }
}
