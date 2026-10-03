import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'api_http_client.dart';

class BlockStatus {
  final bool blockedByMe;
  final bool blockedMe;

  const BlockStatus({required this.blockedByMe, required this.blockedMe});

  bool get isBlocked => blockedByMe || blockedMe;

  factory BlockStatus.fromJson(Map<String, dynamic> json) => BlockStatus(
    blockedByMe: json['blockedByMe'] == true,
    blockedMe: json['blockedMe'] == true,
  );
}

class BlockedUser {
  final int id;
  final String username;
  final String displayName;
  final String? avatar;

  const BlockedUser({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatar,
  });

  factory BlockedUser.fromJson(Map<String, dynamic> json) => BlockedUser(
    id: int.tryParse('${json['id']}') ?? 0,
    username: json['username']?.toString() ?? '',
    displayName:
        json['display_name']?.toString() ?? json['username']?.toString() ?? '',
    avatar: json['avatar']?.toString(),
  );
}

class SafetyService {
  Future<Map<String, String>> _headers() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${prefs.getString('token') ?? ''}',
    };
  }

  Future<void> report({
    required String entityType,
    required int entityId,
    int? reportedUserId,
    required String reason,
    String? details,
  }) async {
    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/safety/reports')),
      headers: await _headers(),
      body: jsonEncode({
        'entityType': entityType,
        'entityId': entityId,
        'reportedUserId': reportedUserId,
        'reason': reason,
        'details': details,
      }),
    );
    if (response.statusCode != 201) {
      throw Exception('Unable to submit report');
    }
  }

  Future<void> blockUser(int userId) async {
    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/safety/blocks/$userId')),
      headers: await _headers(),
    );
    if (response.statusCode != 200) {
      throw Exception('Unable to block user');
    }
  }

  Future<void> unblockUser(int userId) async {
    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/safety/blocks/$userId')),
      headers: await _headers(),
    );
    if (response.statusCode != 200) {
      throw Exception('Unable to unblock user');
    }
  }

  Future<BlockStatus> getBlockStatus(int userId) async {
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/safety/blocks/$userId/status')),
      headers: await _headers(),
    );
    if (response.statusCode != 200) {
      throw Exception('Unable to load block status');
    }
    return BlockStatus.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<List<BlockedUser>> getBlockedUsers() async {
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/safety/blocks')),
      headers: await _headers(),
    );
    if (response.statusCode != 200) {
      throw Exception('Unable to load blocked users');
    }
    final data = jsonDecode(response.body) as List<dynamic>;
    return data
        .map((item) => BlockedUser.fromJson(item as Map<String, dynamic>))
        .toList();
  }
}
