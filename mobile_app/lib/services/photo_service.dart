import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/photo_model.dart';
import '../models/post_comment_model.dart';
import 'api_http_client.dart';
import 'image_compression_service.dart';

class PhotoService {
  Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<List<PhotoModel>> getUserPhotos(int userId) async {
    final token = await _token();

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/photos/user/$userId')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load photos');
    }

    final List data = jsonDecode(response.body);
    return data.map((e) => PhotoModel.fromJson(e)).toList();
  }

  Future<PhotoModel> getPhoto(int photoId) async {
    final token = await _token();

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/photos/$photoId')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load photo');
    }

    return PhotoModel.fromJson(jsonDecode(response.body));
  }

  Future<PhotoModel?> getAvatarPhoto(int userId) async {
    final token = await _token();
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/photos/user/$userId/avatar')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw Exception('Cannot load avatar photo');
    }

    return PhotoModel.fromJson(jsonDecode(response.body));
  }

  Future<void> uploadPhoto({
    required String filePath,
    String description = '',
  }) async {
    final token = await _token();

    final request = http.MultipartRequest(
      'POST',
      Uri.parse(ApiConfig.api('/photos')),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['description'] = description;

    final uploadPath = await ImageCompressionService.compressForPhoto(filePath);

    request.files.add(
      await http.MultipartFile.fromPath(
        'photo',
        uploadPath,
        filename: 'photo.jpg',
        contentType: MediaType('image', 'jpeg'),
      ),
    );

    final response = await request.send();
    final body = await response.stream.bytesToString();

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body);
    }
  }

  Future<void> deletePhoto(int photoId) async {
    final token = await _token();

    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/photos/$photoId')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot delete photo');
    }
  }

  Future<void> likePhoto(int photoId) async {
    final token = await _token();

    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/photos/$photoId/like')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot like photo');
    }
  }

  Future<void> unlikePhoto(int photoId) async {
    final token = await _token();

    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/photos/$photoId/like')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot unlike photo');
    }
  }

  Future<List<PostCommentModel>> getComments(int photoId) async {
    final token = await _token();

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/photos/$photoId/comments')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      throw Exception('Cannot load photo comments');
    }

    final List data = jsonDecode(response.body);
    return data.map((e) => PostCommentModel.fromJson(e)).toList();
  }

  Future<void> addComment({
    required int photoId,
    required String text,
    int? parentCommentId,
  }) async {
    final token = await _token();
    final body = <String, dynamic>{'text': text};
    if (parentCommentId != null) {
      body['parentCommentId'] = parentCommentId;
    }

    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/photos/$photoId/comments')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        response.body.isEmpty ? 'Cannot add photo comment' : response.body,
      );
    }
  }

  Future<void> deleteComment(int commentId) async {
    final token = await _token();

    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/photos/comments/$commentId')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        response.body.isEmpty ? 'Cannot delete photo comment' : response.body,
      );
    }
  }
}
