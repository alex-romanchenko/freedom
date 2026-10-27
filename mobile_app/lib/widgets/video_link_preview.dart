import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/api_config.dart';
import '../services/api_http_client.dart';
import 'cached_media.dart';

String? firstVideoLink(String text) {
  for (final match in RegExp(r'https?://[^\s<>]+', caseSensitive: false).allMatches(text)) {
    final value = match.group(0)!.replaceFirst(RegExp(r'[.,!?)\]}]+$'), '');
    final uri = Uri.tryParse(value);
    final host = uri?.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
    if (['youtube.com', 'm.youtube.com', 'music.youtube.com', 'youtu.be', 'vimeo.com'].contains(host)) return value;
  }
  return null;
}

class VideoLinkPreview extends StatefulWidget {
  final String text;
  const VideoLinkPreview({super.key, required this.text});
  @override
  State<VideoLinkPreview> createState() => _VideoLinkPreviewState();
}

class _VideoLinkPreviewState extends State<VideoLinkPreview> {
  static final _cache = <String, Future<Map<String, dynamic>?>>{};
  Future<Map<String, dynamic>?>? _preview;

  static Future<Map<String, dynamic>?> _fetch(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    if (token == null) return null;
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/link-preview')).replace(queryParameters: {'url': url}),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) throw Exception('Preview unavailable');
    final data = jsonDecode(response.body);
    return data is Map<String, dynamic> ? data : null;
  }

  void _load() {
    final url = firstVideoLink(widget.text);
    if (url == null) { _preview = null; return; }
    if (!_cache.containsKey(url)) {
      if (_cache.length >= 200) _cache.remove(_cache.keys.first);
      _cache[url] = _fetch(url).catchError((Object error) {
        _cache.remove(url);
        return null;
      });
    }
    _preview = _cache[url];
  }

  @override
  void initState() { super.initState(); _load(); }
  @override
  void didUpdateWidget(covariant VideoLinkPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_preview == null) return const SizedBox.shrink();
    return FutureBuilder<Map<String, dynamic>?>(
      future: _preview,
      builder: (context, snapshot) {
        final data = snapshot.connectionState == ConnectionState.done ? snapshot.data : null;
        if (data == null) return const SizedBox.shrink();
        final dark = Theme.of(context).brightness == Brightness.dark;
        final thumbnail = data['thumbnail'] as String?;
        return Container(
          width: 300,
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: (dark ? Colors.white : Colors.black).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: InkWell(
            onTap: () async {
              final uri = Uri.tryParse(data['url'] as String? ?? '');
              if (uri == null || uri.scheme != 'https') return;
              try {
                if (!await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              } catch (_) { /* The original message link remains available. */ }
            },
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(data['provider'] as String? ?? '', style: const TextStyle(fontSize: 12)),
              Text(data['title'] as String? ?? '', maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
              if ((data['author'] as String? ?? '').isNotEmpty)
                Text(data['author'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: AspectRatio(
                  aspectRatio: data['vertical'] == true ? 9 / 16 : 16 / 9,
                  child: Stack(fit: StackFit.expand, children: [
                    const ColoredBox(color: Colors.black),
                    if (thumbnail != null) CachedAppImage(imageUrl: thumbnail, fit: BoxFit.contain),
                    const Center(child: DecoratedBox(
                      decoration: BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                      child: Padding(padding: EdgeInsets.all(10), child: Icon(Icons.play_arrow, color: Colors.white, size: 36)),
                    )),
                  ]),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}
