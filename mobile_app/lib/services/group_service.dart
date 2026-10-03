import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/group_info_model.dart';
import 'api_http_client.dart';
import 'image_compression_service.dart';

class GroupService {
  Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<Map<String, String>> _jsonHeaders() async {
    return {
      'Authorization': 'Bearer ${await _token()}',
      'Content-Type': 'application/json',
    };
  }

  Future<GroupInfoModel> getGroupInfo(int conversationId) async {
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/group-chats/$conversationId')),
      headers: await _jsonHeaders(),
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load group info');
    }

    return GroupInfoModel.fromJson(jsonDecode(response.body));
  }

  Future<void> createGroup({
    required String name,
    required List<int> memberIds,
    String? avatarPath,
  }) async {
    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/group-chats')),
      headers: await _jsonHeaders(),
      body: jsonEncode({'name': name, 'memberIds': memberIds}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(response.body);
    }

    if (avatarPath == null) return;

    final data = jsonDecode(response.body);
    final groupId = int.tryParse('${data['group']?['id']}');

    if (groupId != null) {
      await updateAvatar(groupId, avatarPath);
    }
  }

  Future<String> renameGroup(int conversationId, String name) async {
    final response = await appHttpClient.patch(
      Uri.parse(ApiConfig.api('/group-chats/$conversationId/name')),
      headers: await _jsonHeaders(),
      body: jsonEncode({'name': name}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot rename group');
    }

    final data = jsonDecode(response.body);
    return data['group']['group_name'];
  }

  Future<String?> updateAvatar(int conversationId, String avatarPath) async {
    final request = http.MultipartRequest(
      'PATCH',
      Uri.parse(ApiConfig.api('/group-chats/$conversationId/avatar')),
    );

    request.headers['Authorization'] = 'Bearer ${await _token()}';
    final uploadPath = await ImageCompressionService.compressForAvatar(
      avatarPath,
    );

    request.files.add(
      await http.MultipartFile.fromPath(
        'avatar',
        uploadPath,
        contentType: MediaType('image', 'jpeg'),
      ),
    );

    final response = await request.send();
    final body = await response.stream.bytesToString();

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body);
    }

    final data = jsonDecode(body);
    return data['group']['group_avatar'];
  }

  Future<void> addMembers(int conversationId, List<int> memberIds) async {
    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/group-chats/$conversationId/members')),
      headers: await _jsonHeaders(),
      body: jsonEncode({'memberIds': memberIds}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot add members');
    }
  }

  Future<bool> setNotificationsMuted(int conversationId, bool muted) async {
    final response = await appHttpClient.patch(
      Uri.parse(ApiConfig.api('/group-chats/$conversationId/notifications')),
      headers: await _jsonHeaders(),
      body: jsonEncode({'muted': muted}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot update group notification settings');
    }

    final data = jsonDecode(response.body);
    return data['notifications_muted'] == true;
  }

  Future<void> removeMember(int conversationId, int memberId) async {
    final response = await appHttpClient.delete(
      Uri.parse(
        ApiConfig.api('/group-chats/$conversationId/members/$memberId'),
      ),
      headers: await _jsonHeaders(),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot remove member');
    }
  }

  Future<void> leaveGroup(int conversationId) async {
    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/group-chats/$conversationId/leave')),
      headers: await _jsonHeaders(),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot leave group');
    }
  }

  Future<void> deleteGroup(int conversationId) async {
    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/group-chats/$conversationId')),
      headers: await _jsonHeaders(),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot delete group');
    }
  }
}
