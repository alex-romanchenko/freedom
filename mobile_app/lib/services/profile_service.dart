import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/profile_model.dart';
import 'api_http_client.dart';
import 'image_compression_service.dart';
import '../models/profile_full_model.dart';
import 'session_service.dart';

class ProfileService {
  Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<ProfileModel> getMyProfile() async {
    final token = await _token();

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/users/me')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load profile');
    }

    final data = jsonDecode(response.body);
    return ProfileModel.fromJson(data);
  }

  Future<ProfileModel> updateProfile({
    required String username,
    required String displayName,
    required String firstName,
    required String lastName,
    required String birthDate,
    required String city,
    required String country,
    required String gender,
  }) async {
    final token = await _token();

    final response = await appHttpClient.put(
      Uri.parse(ApiConfig.api('/users/me')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'username': username,
        'displayName': displayName,
        'firstName': firstName,
        'lastName': lastName,
        'birthDate': birthDate.isEmpty ? null : birthDate,
        'city': city,
        'country': country,
        'gender': gender,
      }),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      String message = 'Cannot update profile';
      try {
        final data = jsonDecode(response.body);
        message = data['message'] ?? message;
      } catch (_) {}
      throw Exception(message);
    }

    final data = jsonDecode(response.body);
    return ProfileModel.fromJson(data['user']);
  }

  Future<void> updateLanguage(String language) async {
    final token = await _token();
    final response = await appHttpClient.put(
      Uri.parse(ApiConfig.api('/users/me/language')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'language': language}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot update language');
    }
  }

  Future<void> updateAvatar(String filePath) async {
    final token = await _token();

    final request = http.MultipartRequest(
      'PUT',
      Uri.parse(ApiConfig.api('/users/me/avatar')),
    );

    request.headers['Authorization'] = 'Bearer $token';

    final uploadPath = await ImageCompressionService.compressForAvatar(
      filePath,
    );

    request.files.add(
      await http.MultipartFile.fromPath(
        'avatar',
        uploadPath,
        filename: 'avatar.jpg',
        contentType: MediaType('image', 'jpeg'),
      ),
    );

    final response = await request.send();

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      throw Exception(body);
    }
  }

  Future<void> updateHeader(String filePath) async {
    final token = await _token();

    final request = http.MultipartRequest(
      'PUT',
      Uri.parse(ApiConfig.api('/users/me/header')),
    );

    request.headers['Authorization'] = 'Bearer $token';

    final uploadPath = await ImageCompressionService.compressForHeader(
      filePath,
    );

    request.files.add(
      await http.MultipartFile.fromPath(
        'headerImage',
        uploadPath,
        filename: 'header.jpg',
        contentType: MediaType('image', 'jpeg'),
      ),
    );

    final response = await request.send();

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      throw Exception(body);
    }
  }

  Future<ProfileModel> getUserProfile(String username) async {
    final token = await _token();

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/users/$username')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load user profile');
    }

    final data = jsonDecode(response.body);
    return ProfileModel.fromJson(data['user']);
  }

  Future<void> logout() async {
    await SessionService.clearLocalSession();
  }

  Future<void> deleteAccount(String password) async {
    final token = await _token();
    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/users/me')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'password': password}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      String message = 'Cannot delete account';
      try {
        final data = jsonDecode(response.body);
        message = data['message'] ?? message;
      } catch (_) {}
      throw Exception(message);
    }

    await SessionService.clearLocalSession();
  }

  Future<ProfileFullModel> getFullUserProfile(String username) async {
    final token = await _token();

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/users/$username')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load full profile');
    }

    final data = jsonDecode(response.body);
    return ProfileFullModel.fromJson(data);
  }
}
