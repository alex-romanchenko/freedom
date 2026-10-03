import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/friend_model.dart';
import 'api_http_client.dart';

class FriendService {
  static Future<List<FriendModel>>? _friendsRequest;
  static Future<List<FriendModel>>? _incomingRequestsRequest;

  Future<String?> _getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<Map<String, String>> _headers() async {
    final token = await _getToken();

    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
  }

  Future<List<FriendModel>> getFriends() async {
    final pending = _friendsRequest;
    if (pending != null) return pending;

    final request = _fetchFriends();
    _friendsRequest = request;
    try {
      return await request;
    } finally {
      if (identical(_friendsRequest, request)) _friendsRequest = null;
    }
  }

  Future<List<FriendModel>> _fetchFriends() async {
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/follow')),
      headers: await _headers(),
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load friends');
    }

    final List data = jsonDecode(response.body);
    return data.map((e) => FriendModel.fromJson(e)).toList();
  }

  Future<List<FriendModel>> getIncomingRequests() async {
    final pending = _incomingRequestsRequest;
    if (pending != null) return pending;

    final request = _fetchIncomingRequests();
    _incomingRequestsRequest = request;
    try {
      return await request;
    } finally {
      if (identical(_incomingRequestsRequest, request)) {
        _incomingRequestsRequest = null;
      }
    }
  }

  Future<List<FriendModel>> _fetchIncomingRequests() async {
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/follow/requests/incoming')),
      headers: await _headers(),
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load friend requests');
    }

    final List data = jsonDecode(response.body);
    return data.map((e) => FriendModel.fromJson(e)).toList();
  }

  Future<List<FriendModel>> searchUsers(String query) async {
    final response = await appHttpClient.get(
      Uri.parse(
        ApiConfig.api('/users/search?q=${Uri.encodeQueryComponent(query)}'),
      ),
      headers: await _headers(),
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot search users');
    }

    final List data = jsonDecode(response.body);
    return data.map((e) => FriendModel.fromJson(e)).toList();
  }

  Future<void> markRequestsSeen() async {
    final response = await appHttpClient.put(
      Uri.parse(ApiConfig.api('/follow/requests/seen')),
      headers: await _headers(),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot mark requests as seen');
    }
  }

  Future<void> followUser(int userId) async {
    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/follow/$userId')),
      headers: await _headers(),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot follow user');
    }
  }

  Future<void> unfollowUser(int userId) async {
    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/follow/$userId')),
      headers: await _headers(),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot unfollow user');
    }
  }

  Future<void> ignoreFriendRequest(int userId) async {
    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/follow/requests/$userId')),
      headers: await _headers(),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot ignore friend request');
    }
  }

  Future<List<FriendModel>> getRecommendedUsers({int limit = 20}) async {
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/users/who-to-follow?limit=$limit')),
      headers: await _headers(),
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load user recommendations');
    }

    final List data = jsonDecode(response.body);
    return data.map((item) => FriendModel.fromJson(item)).toList();
  }

  Future<void> dismissRecommendation(int userId) async {
    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/users/who-to-follow/$userId')),
      headers: await _headers(),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot dismiss recommendation');
    }
  }

  Future<Set<String>> getDismissedFeedTips() async {
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/users/feed-onboarding')),
      headers: await _headers(),
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load feed onboarding state');
    }

    final data = jsonDecode(response.body);
    final ids = data is Map ? data['dismissedTipIds'] : null;
    if (ids is! List) return <String>{};
    return ids.map((item) => item.toString()).toSet();
  }

  Future<void> dismissFeedTip(String tipId, {required bool understood}) async {
    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/users/feed-onboarding/$tipId/dismiss')),
      headers: await _headers(),
      body: jsonEncode({'action': understood ? 'understood' : 'hidden'}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot dismiss feed onboarding tip');
    }
  }

  Future<List<FriendModel>> getUserFriends(String username) async {
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/follow/user/$username')),
      headers: await _headers(),
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load user friends');
    }

    final List data = jsonDecode(response.body);
    return data.map((e) => FriendModel.fromJson(e)).toList();
  }
}
