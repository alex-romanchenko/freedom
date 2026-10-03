import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:video_compress/video_compress.dart';

class VideoCompressionService {
  static Future<String> _copyToCache(String path) async {
    final source = File(path);
    if (!await source.exists()) return path;
    final cache = await getTemporaryDirectory();
    final extension = path.contains('.')
        ? path.substring(path.lastIndexOf('.'))
        : '.mp4';
    final target = File(
      '${cache.path}/post_${DateTime.now().microsecondsSinceEpoch}$extension',
    );
    try {
      await source.copy(target.path);
      return target.path;
    } catch (_) {
      return path;
    }
  }

  static Future<String> compressToHd(String path) async {
    final readablePath = await _copyToCache(path);
    final source = File(readablePath);
    if (!await source.exists()) return path;

    try {
      final originalSize = await source.length();
      final media = await VideoCompress.compressVideo(
        readablePath,
        quality: VideoQuality.Res1280x720Quality,
        deleteOrigin: false,
        includeAudio: true,
        frameRate: 30,
      );
      final compressedPath = media?.path;
      if (compressedPath == null || compressedPath.isEmpty) return readablePath;

      final compressed = File(compressedPath);
      if (!await compressed.exists()) return readablePath;

      final compressedSize = await compressed.length();
      if (compressedSize <= 0 || compressedSize >= originalSize) {
        try {
          await compressed.delete();
        } catch (_) {}
        return readablePath;
      }

      return compressedPath;
    } catch (error) {
      return readablePath;
    }
  }
}
