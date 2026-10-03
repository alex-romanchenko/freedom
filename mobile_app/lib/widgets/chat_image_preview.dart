import 'package:flutter/material.dart';

import 'cached_media.dart';

class ChatImagePreview extends StatefulWidget {
  final String imageUrl;
  final String caption;
  final double maxWidth;
  final double maxHeight;
  final VoidCallback? onTap;
  final GestureLongPressStartCallback? onLongPressStart;
  final Widget? header;

  const ChatImagePreview({
    super.key,
    required this.imageUrl,
    required this.caption,
    required this.maxWidth,
    required this.maxHeight,
    this.onTap,
    this.onLongPressStart,
    this.header,
  });

  @override
  State<ChatImagePreview> createState() => _ChatImagePreviewState();
}

class _ChatImagePreviewState extends State<ChatImagePreview> {
  double? _aspectRatio;
  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;

  @override
  void initState() {
    super.initState();
    _resolveAspectRatio();
  }

  @override
  void didUpdateWidget(covariant ChatImagePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _aspectRatio = null;
      _resolveAspectRatio();
    }
  }

  void _resolveAspectRatio() {
    final oldStream = _imageStream;
    final oldListener = _imageListener;
    if (oldStream != null && oldListener != null) {
      oldStream.removeListener(oldListener);
    }

    final stream = cachedMediaProvider(
      widget.imageUrl,
      maxWidth: 1000,
      maxHeight: 1000,
    ).resolve(const ImageConfiguration());
    final listener = ImageStreamListener((info, _) {
      final size = info.image;
      if (!mounted || size.width == 0 || size.height == 0) return;
      setState(() => _aspectRatio = size.width / size.height);
    });
    _imageStream = stream;
    _imageListener = listener;
    stream.addListener(listener);
  }

  @override
  void dispose() {
    final stream = _imageStream;
    final listener = _imageListener;
    if (stream != null && listener != null) stream.removeListener(listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ratio = _aspectRatio ?? 1.5;
    final isTall = ratio < 0.85;
    final width = isTall
        ? (widget.caption.trim().isNotEmpty
              ? widget.maxWidth
              : (widget.maxHeight * ratio).clamp(120.0, widget.maxWidth))
        : widget.maxWidth;
    final height = isTall ? widget.maxHeight : null;

    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.header != null) widget.header!,
          GestureDetector(
            onTap: widget.onTap,
            onLongPressStart: widget.onLongPressStart,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: height,
                child: CachedAppImage(
                  imageUrl: widget.imageUrl,
                  memCacheWidth: 1000,
                  fit: isTall && widget.caption.trim().isNotEmpty
                      ? BoxFit.cover
                      : BoxFit.contain,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
