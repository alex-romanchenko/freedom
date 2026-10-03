class ApiConfig {
  static const String baseUrl = 'https://myfreedomchat.org';
  static const String apiUrl = '$baseUrl/api';

  static String api(String path) => '$apiUrl$path';

  static String fileUrl(String? path) {
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http')) return path;
    if (path.startsWith('/')) return '$baseUrl$path';
    return '$baseUrl/$path';
  }
}
