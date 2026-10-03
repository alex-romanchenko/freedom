import 'package:flutter/material.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../screens/video_view_screen.dart';
import 'cached_media.dart';
import 'controlled_video_player.dart';

class FeedOnboardingTip {
  final String id;
  final String videoFileName;
  final String coverFileName;
  final String titleKey;
  final String descriptionKey;

  const FeedOnboardingTip({
    required this.id,
    required this.videoFileName,
    required this.coverFileName,
    required this.titleKey,
    required this.descriptionKey,
  });

  String get videoUrl => ApiConfig.fileUrl('/uploads/tutorials/$videoFileName');
  String get coverUrl => ApiConfig.fileUrl('/uploads/tutorials/$coverFileName');
}

class FeedOnboardingCard extends StatefulWidget {
  final FeedOnboardingTip tip;
  final Future<void> Function(bool understood) onDismiss;

  const FeedOnboardingCard({
    super.key,
    required this.tip,
    required this.onDismiss,
  });

  @override
  State<FeedOnboardingCard> createState() => _FeedOnboardingCardState();
}

class _FeedOnboardingCardState extends State<FeedOnboardingCard> {
  bool _videoStarted = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 7, 14, 9),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.3 : 0.11),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(
                    color: Color(0xff2563eb),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.lightbulb_outline,
                    color: Colors.white,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('freedom_tip'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        context.tr(widget.tip.titleKey),
                        style: TextStyle(
                          color: colors.onSurface.withValues(alpha: 0.68),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          AspectRatio(
            aspectRatio: 9 / 16,
            child: _videoStarted
                ? ControlledVideoPlayer(
                    videoUrl: widget.tip.videoUrl,
                    autoplay: true,
                    loadPreviewFrame: false,
                    previewAspectRatio: 9 / 16,
                    onFullscreenAtPosition: (position, wasPlaying) {
                      Navigator.of(context, rootNavigator: true).push(
                        MaterialPageRoute(
                          builder: (_) => VideoViewScreen(
                            videoUrl: widget.tip.videoUrl,
                            initialPosition: position,
                            autoplay: wasPlaying,
                          ),
                        ),
                      );
                    },
                  )
                : Semantics(
                    button: true,
                    label: context.tr(widget.tip.titleKey),
                    child: InkWell(
                      onTap: () => setState(() => _videoStarted = true),
                      child: Stack(
                        fit: StackFit.expand,
                        alignment: Alignment.center,
                        children: [
                          CachedAppImage(
                            imageUrl: widget.tip.coverUrl,
                            fit: BoxFit.cover,
                            memCacheWidth: 720,
                            memCacheHeight: 1280,
                          ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.18),
                                ],
                              ),
                            ),
                          ),
                          Center(
                            child: Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.55),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  width: 2,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x55000000),
                                    blurRadius: 18,
                                    offset: Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 48,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Text(
              context.tr(widget.tip.descriptionKey),
              style: const TextStyle(fontSize: 15, height: 1.35),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 10, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => widget.onDismiss(false),
                  child: Text(context.tr('hide_tip')),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  onPressed: () => widget.onDismiss(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: dark
                        ? const Color(0xFF174A73)
                        : const Color(0xFFD8EEFF),
                    foregroundColor: dark
                        ? const Color(0xFFD9EEFF)
                        : const Color(0xFF1769AA),
                    elevation: 0,
                  ),
                  child: Text(context.tr('understood')),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
