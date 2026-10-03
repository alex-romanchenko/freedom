import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/post_model.dart';
import '../models/post_comment_model.dart';
import '../models/post_like_user_model.dart';
import 'api_http_client.dart';
import 'image_compression_service.dart';
import 'video_compression_service.dart';

class PostService {
  Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<List<PostModel>> getFollowingPosts({
    int limit = 20,
    int offset = 0,
  }) async {
    final token = await _token();

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/posts?limit=$limit&offset=$offset')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load posts');
    }

    final List data = jsonDecode(response.body);
    return data.map((e) => PostModel.fromJson(e)).toList();
  }

  Future<List<PostModel>> getMyPosts({int limit = 20, int offset = 0}) async {
    final token = await _token();

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/posts/my?limit=$limit&offset=$offset')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load my posts');
    }

    final List data = jsonDecode(response.body);
    return data.map((e) => PostModel.fromJson(e)).toList();
  }

  Future<PostModel> getPost(int postId) async {
    final token = await _token();

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/posts/$postId')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load post');
    }

    return PostModel.fromJson(jsonDecode(response.body));
  }

  Future<void> createPost({
    required String text,
    String? filePath,
    bool isVideo = false,
    PostUploadCancel? cancelToken,
  }) async {
    final token = await _token();

    final request = http.MultipartRequest(
      'POST',
      Uri.parse(ApiConfig.api('/posts')),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['text'] = text;

    if (filePath != null) {
      final uploadPath = isVideo
          ? await VideoCompressionService.compressToHd(filePath)
          : await ImageCompressionService.compressForPost(filePath);

      request.files.add(
        await http.MultipartFile.fromPath(
          'image',
          uploadPath,
          filename: isVideo ? 'post-video.mp4' : 'post-image.jpg',
          contentType: isVideo
              ? MediaType('video', 'mp4')
              : MediaType('image', 'jpeg'),
        ),
      );
    }

    final client = http.Client();
    cancelToken?._attach(client);
    late final http.StreamedResponse response;
    late final String body;
    try {
      response = await client.send(request);
      body = await response.stream.bytesToString();
    } finally {
      client.close();
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body);
    }
  }

  Future<void> likePost(int postId) async {
    final token = await _token();

    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/posts/$postId/like')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot like post');
    }
  }

  Future<void> unlikePost(int postId) async {
    final token = await _token();

    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/posts/$postId/like')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot unlike post');
    }
  }

  Future<List<PostLikeUserModel>> getPostLikes(
    int postId, {
    String search = '',
    int limit = 20,
    int offset = 0,
  }) async {
    final token = await _token();
    final uri = Uri.parse(ApiConfig.api('/posts/$postId/likes')).replace(
      queryParameters: {
        'search': search,
        'limit': '$limit',
        'offset': '$offset',
      },
    );
    final response = await appHttpClient.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load post likes');
    }

    final List data = jsonDecode(response.body);
    return data.map((item) => PostLikeUserModel.fromJson(item)).toList();
  }

  Future<void> deletePost(int postId) async {
    final token = await _token();

    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/posts/$postId')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot delete post');
    }
  }

  Future<void> updatePost({required int postId, required String text}) async {
    final token = await _token();

    final response = await appHttpClient.put(
      Uri.parse(ApiConfig.api('/posts/$postId')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'text': text}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot update post');
    }
  }

  Future<List<PostCommentModel>> getComments(int postId) async {
    final token = await _token();

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/posts/$postId/comments')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load comments');
    }

    final List data = jsonDecode(response.body);
    return data.map((e) => PostCommentModel.fromJson(e)).toList();
  }

  Future<void> addComment({
    required int postId,
    required String text,
    int? parentCommentId,
  }) async {
    final token = await _token();
    final body = <String, dynamic>{'text': text};
    if (parentCommentId != null) {
      body['parentCommentId'] = parentCommentId;
    }

    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/posts/$postId/comments')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot add comment');
    }
  }

  Future<void> deleteComment(int commentId) async {
    final token = await _token();

    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/posts/comments/$commentId')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final data = response.body.isEmpty ? null : jsonDecode(response.body);
      throw Exception(data?['message'] ?? 'Cannot delete comment');
    }
  }
}

class PostUploadCancel {
  http.Client? _client;
  bool _cancelled = false;

  void _attach(http.Client client) {
    _client = client;
    if (_cancelled) client.close();
  }

  void cancel() {
    _cancelled = true;
    _client?.close();
  }

  bool get isCancelled => _cancelled;
}
