import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../models/user_model.dart';
import 'api_http_client.dart';

class AuthResult {
  final String token;
  final UserModel user;

  AuthResult({required this.token, required this.user});
}

class AuthApiException implements Exception {
  final String message;
  final String? code;
  final int statusCode;

  const AuthApiException(this.message, {this.code, required this.statusCode});

  @override
  String toString() => message;
}

class GoogleAuthResult {
  final AuthResult? session;
  final bool registrationRequired;
  final String? email;

  const GoogleAuthResult._({
    this.session,
    this.registrationRequired = false,
    this.email,
  });

  const GoogleAuthResult.session(AuthResult value) : this._(session: value);

  const GoogleAuthResult.registration({String? email})
    : this._(registrationRequired: true, email: email);
}

class AuthService {
  final http.Client _client;

  AuthService({http.Client? client}) : _client = client ?? appHttpClient;

  Map<String, dynamic> _decodeBody(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      return {};
    } catch (_) {
      return {};
    }
  }

  Future<AuthResult> login({
    required String login,
    required String password,
  }) async {
    final response = await _client.post(
      Uri.parse(ApiConfig.api('/auth/login')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'login': login, 'password': password}),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Login error');
    }

    return AuthResult(
      token: data['token'],
      user: UserModel.fromJson(data['user']),
    );
  }

  Future<GoogleAuthResult> googleLogin({
    required String idToken,
    String? username,
    String? language,
    bool acceptTerms = false,
  }) async {
    final profile = username == null
        ? null
        : {
            'username': username,
            'language': language ?? 'en',
            'acceptTerms': acceptTerms,
          };
    final body = <String, dynamic>{'idToken': idToken};
    if (profile != null) body['profile'] = profile;
    final response = await _client.post(
      Uri.parse(ApiConfig.api('/auth/google')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    final data = _decodeBody(response);

    if (response.statusCode == 200 &&
        data['status'] == 'registration_required') {
      final googleProfile = data['profile'];
      return GoogleAuthResult.registration(
        email: googleProfile is Map ? googleProfile['email']?.toString() : null,
      );
    }
    if ((response.statusCode == 200 || response.statusCode == 201) &&
        data['token'] is String &&
        data['user'] is Map<String, dynamic>) {
      return GoogleAuthResult.session(
        AuthResult(
          token: data['token'] as String,
          user: UserModel.fromJson(data['user'] as Map<String, dynamic>),
        ),
      );
    }

    throw AuthApiException(
      data['message']?.toString() ?? 'Google authentication failed',
      code: data['code']?.toString(),
      statusCode: response.statusCode,
    );
  }

  Future<void> linkGoogle({
    required String freedomToken,
    required String idToken,
    required String password,
  }) async {
    final response = await _client.post(
      Uri.parse(ApiConfig.api('/auth/google/link')),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $freedomToken',
      },
      body: jsonEncode({
        'idToken': idToken,
        'password': password,
        'confirmLink': true,
      }),
    );
    final data = _decodeBody(response);
    if (response.statusCode != 200) {
      throw AuthApiException(
        data['message']?.toString() ?? 'Google account linking failed',
        code: data['code']?.toString(),
        statusCode: response.statusCode,
      );
    }
  }

  Future<String> register({
    required String username,
    required String email,
    required String password,
    required String language,
  }) async {
    final response = await _client.post(
      Uri.parse(ApiConfig.api('/auth/register')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'username': username,
        'email': email,
        'password': password,
        'language': language,
        'acceptTerms': true,
      }),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 201) {
      throw Exception(data['message'] ?? 'Registration error');
    }

    return data['message'] ?? 'User registered successfully';
  }

  Future<String> forgotPassword({required String email}) async {
    final response = await _client.post(
      Uri.parse(ApiConfig.api('/auth/forgot-password')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email}),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Error sending reset email');
    }

    return data['message'] ?? 'Reset link sent to email';
  }

  Future<String> resetPassword({
    required String token,
    required String password,
  }) async {
    final uri = Uri.parse(
      ApiConfig.api('/auth/reset-password'),
    ).replace(queryParameters: {'token': token});

    final response = await _client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'password': password}),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Error resetting password');
    }

    return data['message'] ?? 'Password reset successful';
  }

  Future<String> resendVerificationEmail({required String email}) async {
    final response = await _client.post(
      Uri.parse(ApiConfig.api('/auth/resend-verification')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email}),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Error resending email');
    }

    return data['message'] ?? 'Verification email sent';
  }
}
