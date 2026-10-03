import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

Size calculateVideoPreviewSize(
  double aspectRatio, {
  double maxWidth = 240,
  double maxHeight = 360,
}) {
  final safeAspectRatio = aspectRatio.isFinite && aspectRatio > 0
      ? aspectRatio
      : 1.5;

  var width = maxWidth;
  var height = width / safeAspectRatio;

  if (height > maxHeight) {
    height = maxHeight;
    width = height * safeAspectRatio;
  }

  return Size(width, height);
}

class VideoMessagePreview extends StatefulWidget {
  final String videoUrl;
  final VoidCallback onTap;
  final GestureLongPressStartCallback? onLongPressStart;
  final double maxWidth;
  final double maxHeight;
  final double? initialAspectRatio;
  final Widget? header;
  final bool fillAvailableSpace;

  const VideoMessagePreview({
    super.key,
    required this.videoUrl,
    required this.onTap,
    this.onLongPressStart,
    this.maxWidth = 240,
    this.maxHeight = 360,
    this.initialAspectRatio,
    this.header,
    this.fillAvailableSpace = false,
  });

  @override
  State<VideoMessagePreview> createState() => _VideoMessagePreviewState();
}

class _VideoMessagePreviewState extends State<VideoMessagePreview> {
  static final Map<String, double> _aspectRatioCache = <String, double>{};

  late VideoPlayerController controller;

  @override
  void initState() {
    super.initState();

    controller = VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl))
      ..initialize().then((_) {
        if (!mounted) return;
        final aspectRatio = controller.value.aspectRatio;
        if (aspectRatio.isFinite && aspectRatio > 0) {
          _aspectRatioCache[widget.videoUrl] = aspectRatio;
        }
        setState(() {});
      });
  }

  @override
  void dispose() {
    controller.pause();
    controller.dispose();
    super.dispose();
  }

  Widget buildPreview({required BoxFit fit}) {
    return ColoredBox(
      color: Colors.black,
      child: SizedBox.expand(
        child: controller.value.isInitialized
            ? FittedBox(
                fit: fit,
                child: SizedBox(
                  width: controller.value.size.width,
                  height: controller.value.size.height,
                  child: VideoPlayer(controller),
                ),
              )
            : const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      ),
    );
  }

  Widget buildPlayButton({double size = 54, double iconSize = 34}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        shape: BoxShape.circle,
      ),
      child: Icon(Icons.play_arrow, color: Colors.white, size: iconSize),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cachedAspectRatio = _aspectRatioCache[widget.videoUrl];
    final previewSize = calculateVideoPreviewSize(
      cachedAspectRatio ??
          widget.initialAspectRatio ??
          (controller.value.isInitialized ? controller.value.aspectRatio : 1.5),
      maxWidth: widget.maxWidth,
      maxHeight: widget.maxHeight,
    );

    if (widget.fillAvailableSpace) {
      return GestureDetector(
        onTap: widget.onTap,
        onLongPressStart: widget.onLongPressStart,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 14,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox.expand(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  buildPreview(fit: BoxFit.cover),
                  buildPlayButton(size: 46, iconSize: 30),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: previewSize.width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.header != null) widget.header!,
          GestureDetector(
            onTap: widget.onTap,
            onLongPressStart: widget.onLongPressStart,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 14,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: previewSize.height,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      buildPreview(fit: BoxFit.contain),
                      buildPlayButton(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
