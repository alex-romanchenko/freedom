import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'api_http_client.dart';

class GiphyGif {
  final String id;
  final String title;
  final String url;
  final String previewUrl;
  final int width;
  final int height;

  const GiphyGif({
    required this.id,
    required this.title,
    required this.url,
    required this.previewUrl,
    required this.width,
    required this.height,
  });

  factory GiphyGif.fromJson(Map<String, dynamic> json) => GiphyGif(
    id: json['id']?.toString() ?? '',
    title: json['title']?.toString() ?? '',
    url: json['url']?.toString() ?? '',
    previewUrl: json['previewUrl']?.toString() ?? '',
    width: int.tryParse(json['width']?.toString() ?? '') ?? 0,
    height: int.tryParse(json['height']?.toString() ?? '') ?? 0,
  );
}

class GiphyService {
  Future<List<GiphyGif>> trending() => _get('/gifs/trending?limit=24');

  Future<List<GiphyGif>> search(String query, {String lang = 'uk'}) {
    return _get(
      '/gifs/search?q=${Uri.encodeQueryComponent(query)}&limit=24&lang=$lang',
    );
  }

  Future<List<GiphyGif>> _get(String path) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api(path)),
      headers: token == null ? const {} : {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('GIF request failed (${response.statusCode})');
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final data = List<Map<String, dynamic>>.from(decoded['data'] ?? const []);
    return data
        .map(GiphyGif.fromJson)
        .where((gif) => gif.url.isNotEmpty)
        .toList();
  }
}
