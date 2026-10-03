import 'package:flutter_test/flutter_test.dart';

import 'package:mobile_app/config/api_config.dart';
import 'package:mobile_app/widgets/cached_media.dart';

void main() {
  group('media URL and cache providers', () {
    test('normalizes relative upload paths', () {
      expect(
        ApiConfig.fileUrl('/uploads/avatars/avatar.jpg'),
        'https://myfreedomchat.org/uploads/avatars/avatar.jpg',
      );
    });

    test('does not create an avatar provider for an empty URL', () {
      expect(cachedImageProvider(''), isNull);
    });
    test('preserves absolute media URLs', () {
      const url = 'https://cdn.example.com/avatar.jpg';
      expect(ApiConfig.fileUrl(url), url);
    });
  });
}
