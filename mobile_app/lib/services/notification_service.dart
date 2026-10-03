import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/notification_model.dart';
import 'api_http_client.dart';

class NotificationService {
  Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<Map<String, String>> _headers() async {
    return {
      'Authorization': 'Bearer ${await _token()}',
      'Content-Type': 'application/json',
    };
  }

  Future<List<NotificationModel>> getNotifications({
    int limit = 20,
    int offset = 0,
  }) async {
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/notifications?limit=$limit&offset=$offset')),
      headers: await _headers(),
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load notifications');
    }

    final List data = jsonDecode(response.body);
    return data.map((item) => NotificationModel.fromJson(item)).toList();
  }

  Future<int> getUnreadCount() async {
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/notifications/unread-count')),
      headers: await _headers(),
    );
    if (response.statusCode != 200) {
      throw Exception('Cannot load unread notification count');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return int.tryParse('${data['count'] ?? 0}') ?? 0;
  }

  Future<void> markAllRead() async {
    final response = await appHttpClient.put(
      Uri.parse(ApiConfig.api('/notifications/read')),
      headers: await _headers(),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot mark notifications as read');
    }
  }

  Future<void> deleteNotification(int id) async {
    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/notifications/$id')),
      headers: await _headers(),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot delete notification');
    }
  }
}
