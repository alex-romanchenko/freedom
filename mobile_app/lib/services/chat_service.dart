import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/conversation_model.dart';
import '../models/message_model.dart';
import 'api_http_client.dart';
import 'diagnostic_log.dart';
import 'image_compression_service.dart';
import 'session_service.dart';
import 'video_compression_service.dart';
import 'package:http_parser/http_parser.dart';

class ChatSearchResult {
  final int messageId;
  final int conversationId;
  final String text;
  final DateTime createdAt;
  final int? senderId;
  final String? status;
  final bool isGroup;
  final bool isSaved;
  final String? displayName;
  final String? username;
  final String? avatar;
  final int? userId;
  final String? senderName;

  const ChatSearchResult({
    required this.messageId,
    required this.conversationId,
    required this.text,
    required this.createdAt,
    this.senderId,
    this.status,
    required this.isGroup,
    this.isSaved = false,
    this.displayName,
    this.username,
    this.avatar,
    this.userId,
    this.senderName,
  });

  ConversationModel get conversation => ConversationModel(
    id: conversationId,
    userId: userId,
    displayName: displayName,
    username: username,
    avatar: avatar,
    lastMessageText: text,
    lastMessageCreatedAt: createdAt,
    lastMessageSenderId: senderId,
    lastMessageStatus: status,
    unreadCount: 0,
    type: isGroup ? 'group' : (isSaved ? 'saved' : null),
  );

  factory ChatSearchResult.fromJson(Map<String, dynamic> json) {
    return ChatSearchResult(
      messageId: int.tryParse('${json['messageId']}') ?? 0,
      conversationId: int.tryParse('${json['conversationId']}') ?? 0,
      text: json['text']?.toString() ?? '',
      createdAt:
          DateTime.tryParse('${json['createdAt']}')?.toLocal() ??
          DateTime.now(),
      senderId: int.tryParse('${json['senderId'] ?? ''}'),
      status: json['status']?.toString(),
      isGroup: json['isGroup'] == true,
      isSaved: json['isSaved'] == true,
      displayName: json['displayName']?.toString(),
      username: json['username']?.toString(),
      avatar: json['avatar']?.toString(),
      userId: int.tryParse('${json['userId'] ?? ''}'),
      senderName: json['senderName']?.toString(),
    );
  }
}

class ChatService {
  static Future<List<ConversationModel>>? _conversationsRequest;

  Future<List<Map<String, dynamic>>> getMessageReadReceipts(
    int messageId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/messages/message/$messageId/read-receipts')),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot load message read receipts',
        body: response.body,
      );
    }

    final data = jsonDecode(response.body);
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<bool> getNotificationsMuted(int conversationId) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/messages/$conversationId/notifications')),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot load notification settings');
    }
    return (jsonDecode(response.body) as Map<String, dynamic>)['muted'] == true;
  }

  Future<bool> setNotificationsMuted(int conversationId, bool muted) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final response = await appHttpClient.patch(
      Uri.parse(ApiConfig.api('/messages/$conversationId/notifications')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'muted': muted}),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Cannot update notification settings');
    }
    return (jsonDecode(response.body) as Map<String, dynamic>)['muted'] == true;
  }

  Future<List<Map<String, dynamic>>> getConversationAttachments(
    int conversationId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/messages/$conversationId/attachments')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot load conversation attachments',
        body: response.body,
      );
    }

    final data = jsonDecode(response.body);
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<String>> getConversationImages(int conversationId) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/messages/$conversationId/images')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot load conversation images',
        body: response.body,
      );
    }

    final data = jsonDecode(response.body);
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((item) => item['image']?.toString() ?? '')
        // Keep the gallery deterministic even before the backend has been
        // updated: GIF messages belong only in the conversation timeline.
        .where(
          (path) =>
              path.isNotEmpty &&
              !path.split('?').first.toLowerCase().endsWith('.gif'),
        )
        .toList();
  }

  Future<http.MultipartFile> _mediaFileWithProgress({
    required String path,
    required bool isVideo,
    void Function(int sentBytes, int totalBytes)? onProgress,
  }) async {
    final file = File(path);
    final totalBytes = await file.length();
    var sentBytes = 0;
    var lastReport = DateTime.fromMillisecondsSinceEpoch(0);

    final stream = file.openRead().transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          sentBytes += chunk.length;
          final now = DateTime.now();
          if (sentBytes >= totalBytes ||
              now.difference(lastReport) >= const Duration(milliseconds: 80)) {
            lastReport = now;
            onProgress?.call(sentBytes, totalBytes);
          }
          sink.add(chunk);
        },
      ),
    );

    final lowerPath = path.toLowerCase();
    final videoSubtype = lowerPath.endsWith('.mov') ? 'quicktime' : 'mp4';
    final extension = isVideo && videoSubtype == 'quicktime' ? '.mov' : '.mp4';

    return http.MultipartFile(
      'image',
      http.ByteStream(stream),
      totalBytes,
      filename: isVideo ? 'message-video$extension' : 'message-image.jpg',
      contentType: isVideo
          ? MediaType('video', videoSubtype)
          : MediaType('image', 'jpeg'),
    );
  }

  static final Set<int> _cachedMessageConversations = <int>{};

  static bool usedCachedMessages(int conversationId) =>
      _cachedMessageConversations.contains(conversationId);

  Future<void> _throwForStatus(
    int statusCode, {
    required String fallback,
    String body = '',
  }) async {
    if (SessionService.isUnauthorizedStatus(statusCode)) {
      await SessionService.expireSession();
      throw const UnauthorizedException();
    }

    throw Exception(body.isEmpty ? fallback : body);
  }

  Future<List<ConversationModel>> getConversations() async {
    final pending = _conversationsRequest;
    if (pending != null) return pending;

    final request = _fetchConversations();
    _conversationsRequest = request;
    try {
      return await request;
    } finally {
      if (identical(_conversationsRequest, request)) {
        _conversationsRequest = null;
      }
    }
  }

  Future<List<ConversationModel>> _fetchConversations() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/messages')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot load conversations',
        body: response.body,
      );
    }

    final List data = jsonDecode(response.body);

    return data.map((item) => ConversationModel.fromJson(item)).toList();
  }

  Future<bool> getMessageRequest(
    int conversationId, {
    bool allowLegacy = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/messages/$conversationId/request')),
      headers: {'Authorization': 'Bearer $token'},
    );
    // Established chats can still load history from servers without this route.
    if (allowLegacy && response.statusCode == 404) return false;
    if (response.statusCode != 200) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot load message request',
        body: response.body,
      );
    }
    final data = jsonDecode(response.body);
    if (data is! Map || data['pending'] is! bool) {
      throw const FormatException('Invalid message request status');
    }
    return data['pending'] as bool;
  }

  Future<void> resolveMessageRequest(int conversationId, String action) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/messages/$conversationId/request')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'action': action}),
    );
    if (response.statusCode != 200) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot update message request',
        body: response.body,
      );
    }
  }

  Future<List<MessageModel>> getMessages(
    int conversationId, {
    DateTime? before,
    DateTime? after,
    int limit = 20,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final query = <String, String>{
      'limit': limit.toString(),
      if (before != null) 'before': before.toUtc().toIso8601String(),
      if (after != null) 'after': after.toUtc().toIso8601String(),
    };

    final cacheKey = 'cached_messages_$conversationId';
    try {
      final response = await appHttpClient.get(
        Uri.parse(
          ApiConfig.api('/messages/$conversationId'),
        ).replace(queryParameters: query),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode != 200) {
        await _throwForStatus(
          response.statusCode,
          fallback: 'Cannot load messages',
          body: response.body,
        );
      }

      final List data = jsonDecode(response.body);
      final messages = data.map((e) => MessageModel.fromJson(e)).toList();
      if (before == null && after == null) {
        await prefs.setString(
          cacheKey,
          jsonEncode(messages.map((message) => message.toJson()).toList()),
        );
        _cachedMessageConversations.remove(conversationId);
      }
      return messages;
    } catch (error) {
      if (before == null && after == null) {
        final cached = prefs.getString(cacheKey);
        if (cached != null && cached.isNotEmpty) {
          final List data = jsonDecode(cached);
          _cachedMessageConversations.add(conversationId);
          return data
              .map(
                (item) => MessageModel.fromJson(
                  Map<String, dynamic>.from(item as Map),
                ),
              )
              .toList();
        }
      }

      rethrow;
    }
  }

  Future<List<ChatSearchResult>> searchMessages({
    required String query,
    int limit = 20,
    int offset = 0,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final response = await appHttpClient.get(
      Uri.parse(ApiConfig.api('/messages/search')).replace(
        queryParameters: {
          'q': query,
          'limit': limit.toString(),
          'offset': offset.toString(),
        },
      ),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot search messages',
        body: response.body,
      );
    }

    final List data = jsonDecode(response.body);
    return data
        .map(
          (item) => ChatSearchResult.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList();
  }

  Future<MessageModel> sendTextMessage({
    required ConversationModel conversation,
    required String text,
    String? clientMessageId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final String path = conversation.isGroup
        ? '/messages/group/${conversation.id}'
        : '/messages/${conversation.userId}';

    final request = http.MultipartRequest(
      'POST',
      Uri.parse(ApiConfig.api(path)),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['text'] = text;
    if (clientMessageId != null && clientMessageId.isNotEmpty) {
      request.fields['clientMessageId'] = clientMessageId;
    }

    final response = await request.send();
    final body = await response.stream.bytesToString();

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot send message',
        body: body,
      );
    }

    final data = jsonDecode(body);
    return MessageModel.fromJson(Map<String, dynamic>.from(data['data']));
  }

  Future<MessageModel> sendAudioMessage({
    required ConversationModel conversation,
    required String filePath,
    required int duration,
    String text = '',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final String path = conversation.isGroup
        ? '/messages/group-audio/${conversation.id}'
        : '/messages/audio/${conversation.userId}';

    final request = http.MultipartRequest(
      'POST',
      Uri.parse(ApiConfig.api(path)),
    );

    request.headers['Authorization'] = 'Bearer $token';

    request.files.add(
      await http.MultipartFile.fromPath(
        'audio',
        filePath,
        filename: 'voice-message.m4a',
        contentType: MediaType('audio', 'mp4'),
      ),
    );

    request.fields['audioDuration'] = duration.toString();
    request.fields['text'] = text;

    final response = await request.send();

    performanceLog('STATUS = ${response.statusCode}');

    final body = await response.stream.bytesToString();

    performanceLog('BODY = $body');

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot send audio',
        body: body,
      );
    }

    final data = jsonDecode(body);
    return MessageModel.fromJson(Map<String, dynamic>.from(data['data']));
  }

  Future<MessageModel> sendMediaMessage({
    required ConversationModel conversation,
    required String filePath,
    required bool isVideo,
    double? videoAspectRatio,
    String? mediaBatchId,
    String text = '',
    void Function(int totalBytes)? onPrepared,
    void Function(int sentBytes, int totalBytes)? onProgress,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final String path = conversation.isGroup
        ? '/messages/group/${conversation.id}'
        : '/messages/${conversation.userId}';

    final request = http.MultipartRequest(
      'POST',
      Uri.parse(ApiConfig.api(path)),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['text'] = text;
    if (isVideo && videoAspectRatio != null && videoAspectRatio > 0) {
      request.fields['videoAspectRatio'] = videoAspectRatio.toString();
    }
    if (mediaBatchId != null && mediaBatchId.isNotEmpty) {
      request.fields['mediaBatchId'] = mediaBatchId;
    }

    final uploadPath = isVideo
        ? await VideoCompressionService.compressToHd(filePath)
        : await ImageCompressionService.compressForMessage(filePath);
    final uploadSize = await File(uploadPath).length();
    onPrepared?.call(uploadSize);

    request.files.add(
      await _mediaFileWithProgress(
        path: uploadPath,
        isVideo: isVideo,
        onProgress: onProgress,
      ),
    );

    final response = await request.send();
    final body = await response.stream.bytesToString();

    performanceLog('MEDIA SEND STATUS = ${response.statusCode}');
    performanceLog('MEDIA SEND BODY = $body');

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot send media',
        body: body,
      );
    }

    final data = jsonDecode(body);
    return MessageModel.fromJson(Map<String, dynamic>.from(data['data']));
  }

  /// Uploads a GIF without image compression, otherwise the animation would be
  /// flattened into a static JPEG by [sendMediaMessage].
  Future<MessageModel> sendGifMessage({
    required ConversationModel conversation,
    required String filePath,
    String text = '',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final path = conversation.isGroup
        ? '/messages/group/${conversation.id}'
        : '/messages/${conversation.userId}';
    final request = http.MultipartRequest(
      'POST',
      Uri.parse(ApiConfig.api(path)),
    );
    request.headers['Authorization'] = 'Bearer $token';
    request.fields['text'] = text;
    request.files.add(
      await http.MultipartFile.fromPath(
        'image',
        filePath,
        filename: 'giphy.gif',
        contentType: MediaType('image', 'gif'),
      ),
    );

    final response = await request.send();
    final body = await response.stream.bytesToString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot send GIF',
        body: body,
      );
    }
    final data = jsonDecode(body) as Map<String, dynamic>;
    return MessageModel.fromJson(Map<String, dynamic>.from(data['data']));
  }

  Future<MessageModel> sendFileMessage({
    required ConversationModel conversation,
    required String filePath,
    required String fileName,
    bool isMusic = false,
    int? audioDuration,
    String text = '',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final String path = conversation.isGroup
        ? '/messages/group-file/${conversation.id}'
        : '/messages/file/${conversation.userId}';

    final request = http.MultipartRequest(
      'POST',
      Uri.parse(ApiConfig.api(path)),
    );

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['text'] = text;
    if (isMusic) {
      // Do not instantiate a second just_audio player merely to inspect a
      // file. The background integration has one global player; the picker
      // already supplies duration for newly selected music.
      request.fields['audioDuration'] = (audioDuration ?? 0).toString();
    }
    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        filePath,
        filename: fileName,
        contentType: isMusic
            ? MediaType('audio', 'mpeg')
            : MediaType('application', 'octet-stream'),
      ),
    );

    final response = await request.send();
    final body = await response.stream.bytesToString();

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot send file',
        body: body,
      );
    }

    final data = jsonDecode(body);
    return MessageModel.fromJson(Map<String, dynamic>.from(data['data']));
  }

  Future<void> deleteMessage(int messageId) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/messages/message/$messageId')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot delete message',
        body: response.body,
      );
    }
  }

  Future<void> clearConversation(int conversationId) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/messages/conversations/$conversationId/clear')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot clear chat',
        body: response.body,
      );
    }

    await prefs.remove('cached_messages_$conversationId');
    _cachedMessageConversations.remove(conversationId);
  }

  Future<void> deleteConversation(ConversationModel conversation) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    if (conversation.isGroup) {
      final leaveResponse = await appHttpClient.delete(
        Uri.parse(ApiConfig.api('/group-chats/${conversation.id}/leave')),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (leaveResponse.statusCode >= 200 && leaveResponse.statusCode < 300) {
        return;
      }

      final deleteResponse = await appHttpClient.delete(
        Uri.parse(ApiConfig.api('/group-chats/${conversation.id}')),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (deleteResponse.statusCode >= 200 && deleteResponse.statusCode < 300) {
        return;
      }

      await _throwForStatus(
        deleteResponse.statusCode,
        fallback: 'Cannot delete chat',
        body: deleteResponse.body,
      );
    }

    final response = await appHttpClient.delete(
      Uri.parse(ApiConfig.api('/messages/conversations/${conversation.id}')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot delete chat',
        body: response.body,
      );
    }

    await prefs.remove('cached_messages_${conversation.id}');
    _cachedMessageConversations.remove(conversation.id);
  }

  Future<void> markAsRead(int conversationId) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/messages/$conversationId/read')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot mark messages as read',
        body: response.body,
      );
    }
  }

  Future<void> markReactionsAsSeen(int conversationId) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/messages/$conversationId/reactions/seen')),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'Failed to mark reactions as seen: ${response.statusCode}',
      );
    }
  }

  Future<String> updateMessage({
    required int messageId,
    required String text,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final response = await appHttpClient.put(
      Uri.parse(ApiConfig.api('/messages/message/$messageId')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'text': text}),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot update message',
        body: response.body,
      );
    }

    final data = jsonDecode(response.body);
    return data['text'];
  }

  Future<void> forwardMessage({
    required ConversationModel conversation,
    required MessageModel message,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/messages/forward')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'messageId': message.id,
        'isGroup': conversation.isGroup,
        if (conversation.isGroup) 'conversationId': conversation.id,
        if (!conversation.isGroup) 'userId': conversation.userId,
      }),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot forward message',
        body: response.body,
      );
    }
  }

  Future<void> forwardMessageId({
    required ConversationModel conversation,
    required int messageId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/messages/forward')),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'messageId': messageId,
        'isGroup': conversation.isGroup,
        if (conversation.isGroup) 'conversationId': conversation.id,
        if (!conversation.isGroup) 'userId': conversation.userId,
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: 'Cannot forward message',
        body: response.body,
      );
    }
  }

  Future<ConversationModel> createConversation(int userId) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    final response = await appHttpClient.post(
      Uri.parse(ApiConfig.api('/messages/conversations/$userId')),
      headers: {'Authorization': 'Bearer $token'},
    );

    final data = jsonDecode(response.body);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForStatus(
        response.statusCode,
        fallback: data['message'] ?? 'Cannot create conversation',
        body: response.body,
      );
    }

    final conversationJson = data['conversation'];

    return ConversationModel.fromJson({
      ...conversationJson,
      'user_id': userId,
      'type': conversationJson['is_group'] == true ? 'group' : null,
    });
  }

  Future<ConversationModel> createSavedConversation() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = int.tryParse(prefs.getString('userId') ?? '');
    if (userId == null || userId <= 0) {
      throw Exception('Cannot identify the current user');
    }

    final conversation = await createConversation(userId);
    return ConversationModel(
      id: conversation.id,
      userId: userId,
      unreadCount: 0,
      type: 'saved',
    );
  }
}
