import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/services/auth_service.dart';

void main() {
  test('email registration no longer sends a display name', () async {
    final service = AuthService(
      client: MockClient((request) async {
        expect(jsonDecode(request.body), {
          'username': 'Tester12',
          'email': 'tester@example.com',
          'password': 'password123',
          'language': 'en',
          'acceptTerms': true,
        });
        return http.Response(jsonEncode({'message': 'Created'}), 201);
      }),
    );

    await service.register(
      username: 'Tester12',
      email: 'tester@example.com',
      password: 'password123',
      language: 'en',
    );
  });

  test('Google login returns an existing Freedom session', () async {
    final service = AuthService(
      client: MockClient((request) async {
        expect(request.url.path, '/api/auth/google');
        expect(jsonDecode(request.body), {'idToken': 'google-token'});
        return http.Response(
          jsonEncode({
            'token': 'freedom-token',
            'user': {
              'id': 12,
              'username': 'Tester12',
              'email': 'tester@example.com',
              'displayName': 'Tester12',
              'language': 'uk',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final result = await service.googleLogin(idToken: 'google-token');

    expect(result.session?.token, 'freedom-token');
    expect(result.session?.user.username, 'Tester12');
    expect(result.session?.user.displayName, 'Tester12');
    expect(result.registrationRequired, isFalse);
  });

  test('Google login reports that a username is required', () async {
    final service = AuthService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'status': 'registration_required',
            'profile': {'email': 'new@gmail.com'},
          }),
          200,
        ),
      ),
    );

    final result = await service.googleLogin(idToken: 'google-token');

    expect(result.registrationRequired, isTrue);
    expect(result.email, 'new@gmail.com');
    expect(result.session, isNull);
  });

  test(
    'Google registration sends only the validated Freedom profile',
    () async {
      final service = AuthService(
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['idToken'], 'google-token');
          expect(body['profile'], {
            'username': 'NewUser7',
            'language': 'en',
            'acceptTerms': true,
          });
          return http.Response(
            jsonEncode({
              'token': 'freedom-token',
              'user': {
                'id': 13,
                'username': 'NewUser7',
                'email': 'new@gmail.com',
              },
            }),
            201,
          );
        }),
      );

      final result = await service.googleLogin(
        idToken: 'google-token',
        username: 'NewUser7',
        language: 'en',
        acceptTerms: true,
      );

      expect(result.session?.user.username, 'NewUser7');
    },
  );

  test('Google link sends the Freedom bearer token and confirmation', () async {
    final service = AuthService(
      client: MockClient((request) async {
        expect(request.url.path, '/api/auth/google/link');
        expect(request.headers['authorization'], 'Bearer freedom-token');
        expect(jsonDecode(request.body), {
          'idToken': 'google-token',
          'password': 'password123',
          'confirmLink': true,
        });
        return http.Response('{}', 200);
      }),
    );

    await service.linkGoogle(
      freedomToken: 'freedom-token',
      idToken: 'google-token',
      password: 'password123',
    );
  });

  test('Google API errors preserve the backend code', () async {
    final service = AuthService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'code': 'GOOGLE_LINK_REQUIRED',
            'message': 'Link required',
          }),
          409,
        ),
      ),
    );

    await expectLater(
      service.googleLogin(idToken: 'google-token'),
      throwsA(
        isA<AuthApiException>()
            .having((error) => error.code, 'code', 'GOOGLE_LINK_REQUIRED')
            .having((error) => error.statusCode, 'statusCode', 409),
      ),
    );
  });
}
