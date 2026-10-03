import 'package:flutter/services.dart';

class NativeFileActions {
  static const MethodChannel _channel = MethodChannel('freedom/pip');

  static Future<bool> downloadUrl(String url, {String? name}) async {
    return await _channel.invokeMethod<bool>('downloadUrl', {
          'url': url,
          'name': name,
        }) ??
        false;
  }

  static Future<bool> shareText(String text) async {
    return await _channel.invokeMethod<bool>('shareText', {'text': text}) ??
        false;
  }

  static Future<bool> shareFile(
    String pathOrUri, {
    String? name,
    String? mimeType,
  }) async {
    return await _channel.invokeMethod<bool>('shareFile', {
          'path': pathOrUri,
          'name': name,
          'mimeType': mimeType,
        }) ??
        false;
  }
}
