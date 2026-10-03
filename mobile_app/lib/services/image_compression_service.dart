import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_size_getter/file_input.dart';
import 'package:image_size_getter/image_size_getter.dart';
import 'package:path_provider/path_provider.dart';

class ImageCompressionService {
  static const Set<String> _supportedExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.heic',
    '.heif',
  };

  static bool canCompress(String path) {
    final lower = path.toLowerCase();
    return _supportedExtensions.any(lower.endsWith);
  }

  static Future<String> compressForMessage(String path) {
    return _compress(
      path,
      prefix: 'message-image',
      maxWidth: 1000,
      maxHeight: 1000,
      maxPixels: 1000000,
      quality: 80,
    );
  }

  static Future<String> compressForPost(String path) {
    return _compress(
      path,
      prefix: 'post-image',
      maxWidth: 1600,
      maxHeight: 1600,
      quality: 80,
    );
  }

  static Future<String> compressForPhoto(String path) {
    return _compress(
      path,
      prefix: 'profile-photo',
      maxWidth: 1600,
      maxHeight: 1600,
      quality: 80,
    );
  }

  static Future<String> compressForAvatar(String path) {
    return _compress(
      path,
      prefix: 'avatar',
      maxWidth: 512,
      maxHeight: 512,
      quality: 80,
    );
  }

  static Future<String> compressForHeader(String path) {
    return _compress(
      path,
      prefix: 'header-image',
      maxWidth: 1800,
      maxHeight: 900,
      quality: 82,
    );
  }

  static Future<String> _compress(
    String path, {
    required String prefix,
    required int maxWidth,
    required int maxHeight,
    int? maxPixels,
    required int quality,
  }) async {
    if (!canCompress(path)) return path;

    try {
      final source = File(path);
      if (!await source.exists()) return path;

      final tempDir = await getTemporaryDirectory();
      final targetPath =
          '${tempDir.path}/$prefix-${DateTime.now().microsecondsSinceEpoch}.jpg';
      var targetWidth = maxWidth;
      var targetHeight = maxHeight;

      try {
        final rawSize = ImageSizeGetter.getSizeResult(FileInput(source)).size;
        final sourceWidth = rawSize.needRotate ? rawSize.height : rawSize.width;
        final sourceHeight = rawSize.needRotate
            ? rawSize.width
            : rawSize.height;
        if (sourceWidth > 0 && sourceHeight > 0) {
          var scale = math.min(
            1.0,
            math.min(maxWidth / sourceWidth, maxHeight / sourceHeight),
          );
          if (maxPixels != null && sourceWidth * sourceHeight > maxPixels) {
            scale = math.min(
              scale,
              math.sqrt(maxPixels / (sourceWidth * sourceHeight)),
            );
          }
          targetWidth = math.max(1, (sourceWidth * scale).round());
          targetHeight = math.max(1, (sourceHeight * scale).round());
        }
      } catch (_) {}

      final compressed = await FlutterImageCompress.compressAndGetFile(
        source.absolute.path,
        targetPath,
        minWidth: targetWidth,
        minHeight: targetHeight,
        quality: quality,
        format: CompressFormat.jpeg,
        keepExif: false,
      );

      if (compressed == null) return path;

      final compressedFile = File(compressed.path);
      if (!await compressedFile.exists()) return path;

      final originalSize = await source.length();
      final compressedSize = await compressedFile.length();
      if (compressedSize <= 0 || compressedSize >= originalSize) {
        try {
          await compressedFile.delete();
        } catch (_) {}
        return path;
      }

      return compressed.path;
    } catch (error) {
      return path;
    }
  }
}
