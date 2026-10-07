import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

// Keep feed/chat thumbnails well below the dimensions of modern phone photos.
// A 4000x3000 image decoded at its original size occupies roughly 48 MB of
// memory, even when the widget only paints a small preview.
const int _maxAutomaticDecodeDimension = 1440;

double? _finiteDimension(double? value, double constrainedValue) {
  if (value != null && value.isFinite && value > 0) return value;
  if (constrainedValue.isFinite && constrainedValue > 0) {
    return constrainedValue;
  }
  return null;
}

int? _automaticDecodeDimension(double? logicalSize, double pixelRatio) {
  if (logicalSize == null) return null;
  return (logicalSize * pixelRatio).ceil().clamp(
    1,
    _maxAutomaticDecodeDimension,
  );
}

final CacheManager freedomImageCacheManager = CacheManager(
  Config(
    'freedom-image-cache-v1',
    stalePeriod: const Duration(days: 21),
    maxNrOfCacheObjects: 400,
  ),
);

final CacheManager freedomAvatarCacheManager = CacheManager(
  Config(
    'freedom-avatar-cache-v2',
    stalePeriod: const Duration(days: 60),
    maxNrOfCacheObjects: 800,
  ),
);

ImageProvider? cachedImageProvider(String? imageUrl, {int cacheSize = 160}) {
  if (imageUrl == null || imageUrl.isEmpty) return null;
  final provider = CachedNetworkImageProvider(
    imageUrl,
    cacheKey: imageUrl,
    cacheManager: freedomAvatarCacheManager,
  );
  return ResizeImage.resizeIfNeeded(cacheSize, cacheSize, provider);
}

ImageProvider cachedMediaProvider(
  String imageUrl, {
  int? maxWidth,
  int? maxHeight,
}) {
  final provider = CachedNetworkImageProvider(
    imageUrl,
    cacheKey: imageUrl,
    cacheManager: freedomImageCacheManager,
  );
  return ResizeImage.resizeIfNeeded(maxWidth, maxHeight, provider);
}

Future<void> evictCachedImage(String imageUrl) async {
  if (imageUrl.isEmpty) return;
  await freedomAvatarCacheManager.removeFile(imageUrl);
  await freedomImageCacheManager.removeFile(imageUrl);
  await CachedNetworkImage.evictFromCache(imageUrl, cacheKey: imageUrl);
}

class CachedAppImage extends StatelessWidget {
  final String imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final int? memCacheWidth;
  final int? memCacheHeight;

  const CachedAppImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.memCacheWidth,
    this.memCacheHeight,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final pixelRatio = MediaQuery.devicePixelRatioOf(context);
        final logicalWidth = _finiteDimension(width, constraints.maxWidth);
        final logicalHeight = _finiteDimension(height, constraints.maxHeight);
        final decodeWidth =
            memCacheWidth ??
            _automaticDecodeDimension(logicalWidth, pixelRatio);
        // Decode using one dimension so non-square sources keep their aspect
        // ratio. BoxFit then crops the original proportions to the preview.
        final decodeHeight = decodeWidth == null
            ? memCacheHeight ??
                _automaticDecodeDimension(logicalHeight, pixelRatio)
            : null;

        final image = CachedNetworkImage(
          imageUrl: imageUrl,
          cacheKey: imageUrl,
          cacheManager: freedomImageCacheManager,
          width: width,
          height: height,
          fit: fit,
          memCacheWidth: decodeWidth,
          memCacheHeight: decodeHeight,
          fadeInDuration: const Duration(milliseconds: 120),
          fadeOutDuration: Duration.zero,
          useOldImageOnUrlChange: true,
          placeholder: (_, _) {
            return Container(
              width: width,
              height: height,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
            );
          },
          errorWidget: (_, _, _) => Container(
            width: width,
            height: height,
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            alignment: Alignment.center,
            child: Icon(
              Icons.broken_image_outlined,
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.5),
            ),
          ),
        );

        if (borderRadius == null) return image;
        return ClipRRect(borderRadius: borderRadius!, child: image);
      },
    );
  }
}

/// Displays only the first frame of an animated image while reusing the
/// application's persistent media cache.
class StaticCachedAppImage extends StatefulWidget {
  final String imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final int? memCacheWidth;
  final int? memCacheHeight;

  const StaticCachedAppImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.memCacheWidth,
    this.memCacheHeight,
  });

  @override
  State<StaticCachedAppImage> createState() => _StaticCachedAppImageState();
}

class _StaticCachedAppImageState extends State<StaticCachedAppImage> {
  ui.Image? _image;
  bool _failed = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loadFirstFrame();
  }

  @override
  void didUpdateWidget(covariant StaticCachedAppImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.memCacheWidth != widget.memCacheWidth ||
        oldWidget.memCacheHeight != widget.memCacheHeight) {
      _image?.dispose();
      _image = null;
      _failed = false;
      _loadFirstFrame();
    }
  }

  Future<void> _loadFirstFrame() async {
    final generation = ++_loadGeneration;
    ui.Codec? codec;
    ui.Image? decodedImage;

    try {
      final file = await freedomImageCacheManager.getSingleFile(
        widget.imageUrl,
        key: widget.imageUrl,
      );
      final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
      codec = await ui.instantiateImageCodecFromBuffer(
        buffer,
        targetWidth: widget.memCacheWidth,
        targetHeight: widget.memCacheHeight,
      );
      final frame = await codec.getNextFrame();
      decodedImage = frame.image;

      if (!mounted || generation != _loadGeneration) {
        decodedImage.dispose();
        return;
      }

      setState(() {
        _image = decodedImage;
        _failed = false;
      });
      decodedImage = null;
    } catch (_) {
      decodedImage?.dispose();
      if (mounted && generation == _loadGeneration) {
        setState(() => _failed = true);
      }
    } finally {
      codec?.dispose();
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (_image != null) {
      child = RawImage(
        image: _image,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
      );
    } else {
      child = Container(
        width: widget.width,
        height: widget.height,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: _failed
            ? Icon(
                Icons.broken_image_outlined,
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.5),
              )
            : null,
      );
    }

    final radius = widget.borderRadius;
    return radius == null
        ? child
        : ClipRRect(borderRadius: radius, child: child);
  }
}
