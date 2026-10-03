import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'cached_media.dart';

class CompactMediaPreview extends StatelessWidget {
  final String type;
  final String mediaUrl;
  final double width;
  final double height;
  final BorderRadius borderRadius;

  const CompactMediaPreview({
    super.key,
    required this.type,
    required this.mediaUrl,
    required this.width,
    required this.height,
    required this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    if (type == 'video') {
      return StaticVideoFramePreview(
        videoUrl: mediaUrl,
        width: width,
        height: height,
        borderRadius: borderRadius,
      );
    }

    if (type == 'gif') {
      return StaticCachedAppImage(
        imageUrl: mediaUrl,
        width: width,
        height: height,
        fit: BoxFit.cover,
        memCacheWidth: (width * 2.5).round(),
        memCacheHeight: (height * 2.5).round(),
        borderRadius: borderRadius,
      );
    }

    return CachedAppImage(
      imageUrl: mediaUrl,
      width: width,
      height: height,
      fit: BoxFit.cover,
      memCacheWidth: (width * 2.5).round(),
      memCacheHeight: (height * 2.5).round(),
      borderRadius: borderRadius,
    );
  }
}

class StaticVideoFramePreview extends StatefulWidget {
  final String videoUrl;
  final double width;
  final double height;
  final BorderRadius borderRadius;

  const StaticVideoFramePreview({
    super.key,
    required this.videoUrl,
    required this.width,
    required this.height,
    required this.borderRadius,
  });

  @override
  State<StaticVideoFramePreview> createState() =>
      _StaticVideoFramePreviewState();
}

class _StaticVideoFramePreviewState extends State<StaticVideoFramePreview> {
  VideoPlayerController? _controller;
  int _generation = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void didUpdateWidget(covariant StaticVideoFramePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl) {
      _releaseController();
      _failed = false;
      _initialize();
    }
  }

  Future<void> _initialize() async {
    final generation = ++_generation;
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.videoUrl),
    );
    _controller = controller;

    try {
      await controller.initialize();
      await controller.pause();
      if (!mounted ||
          generation != _generation ||
          !identical(controller, _controller)) {
        return;
      }
      setState(() {});
    } catch (_) {
      if (identical(controller, _controller)) {
        _controller = null;
        await controller.dispose();
      }
      if (mounted && generation == _generation) {
        setState(() => _failed = true);
      }
    }
  }

  void _releaseController() {
    _generation++;
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.pause();
      controller.dispose();
    }
  }

  @override
  void dispose() {
    _releaseController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final initialized = controller?.value.isInitialized == true;

    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            alignment: Alignment.center,
            fit: StackFit.expand,
            children: [
              if (initialized)
                FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: controller!.value.size.width,
                    height: controller.value.size.height,
                    child: VideoPlayer(controller),
                  ),
                )
              else if (_failed)
                const Icon(
                  Icons.videocam_off_outlined,
                  color: Colors.white70,
                  size: 18,
                )
              else
                const Center(
                  child: SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: Colors.white70,
                    ),
                  ),
                ),
              if (initialized)
                Center(
                  child: Container(
                    width: widget.width < 36 ? 17 : 22,
                    height: widget.width < 36 ? 17 : 22,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: widget.width < 36 ? 14 : 18,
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
