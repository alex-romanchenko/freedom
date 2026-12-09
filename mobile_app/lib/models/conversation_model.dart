class ConversationMediaPreview {
  final String type;
  final String path;

  const ConversationMediaPreview({required this.type, required this.path});

  factory ConversationMediaPreview.fromJson(Map<String, dynamic> json) {
    return ConversationMediaPreview(
      type: json['type']?.toString() ?? '',
      path: json['path']?.toString() ?? '',
    );
  }
}

class ConversationModel {
  final int id;
  final int? userId;
  final String? displayName;
  final String? username;
  final String? avatar;
  final String? lastMessageText;
  final DateTime? lastMessageCreatedAt;
  final int? lastMessageSenderId;
  final String? lastMessageStatus;
  final String? lastMessageImage;
  final String? lastMessageVideo;
  final String? lastMessageAudio;
  final String? lastMessageFile;
  final String? lastMessageFileName;
  final String? lastMessageFileMime;
  final List<ConversationMediaPreview> lastMessageMediaPreviews;
  final DateTime? lastSeen;
  final int unreadCount;
  final int mentionUnreadCount;
  final Map<String, dynamic>? reactionPreview;
  final String? type;
  final bool messageRequest;

  bool get isGroup => type == 'group';
  bool get isSaved => type == 'saved';

  ConversationModel({
    required this.id,
    this.userId,
    this.displayName,
    this.username,
    this.avatar,
    this.lastMessageText,
    this.lastMessageCreatedAt,
    this.lastMessageSenderId,
    this.lastMessageStatus,
    this.lastMessageImage,
    this.lastMessageVideo,
    this.lastMessageAudio,
    this.lastMessageFile,
    this.lastMessageFileName,
    this.lastMessageFileMime,
    this.lastMessageMediaPreviews = const [],
    this.lastSeen,
    required this.unreadCount,
    this.mentionUnreadCount = 0,
    this.reactionPreview,
    this.type,
    this.messageRequest = false,
  });

  factory ConversationModel.fromJson(Map<String, dynamic> json) {
    final rawLastSeen = json['last_seen'] ?? json['lastSeen'];
    final rawLastMessageCreatedAt =
        json['last_message_created_at'] ?? json['lastMessageCreatedAt'];

    return ConversationModel(
      id: json['id'],
      userId: json['user_id'],
      displayName: json['display_name'] ?? json['group_name'],
      username: json['username'],
      avatar: json['avatar'] ?? json['group_avatar'],
      lastMessageText: json['last_message_text'],
      lastMessageCreatedAt: rawLastMessageCreatedAt == null
          ? null
          : DateTime.tryParse(rawLastMessageCreatedAt.toString())?.toLocal(),
      lastMessageSenderId: int.tryParse(
        '${json['last_message_sender_id'] ?? ''}',
      ),
      lastMessageStatus: json['last_message_status'],
      lastMessageImage: json['last_message_image'],
      lastMessageVideo: json['last_message_video'],
      lastMessageAudio: json['last_message_audio'],
      lastMessageFile: json['last_message_file'],
      lastMessageFileName: json['last_message_file_name'],
      lastMessageFileMime: json['last_message_file_mime'],
      lastMessageMediaPreviews:
          (json['last_message_media_previews'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map(
                (item) => ConversationMediaPreview.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .where((item) => item.type.isNotEmpty && item.path.isNotEmpty)
              .toList(growable: false),
      lastSeen: rawLastSeen == null
          ? null
          : DateTime.tryParse(rawLastSeen.toString())?.toLocal(),
      unreadCount: int.tryParse('${json['unread_count'] ?? 0}') ?? 0,
      mentionUnreadCount:
          int.tryParse('${json['mention_unread_count'] ?? 0}') ?? 0,
      reactionPreview: json['reaction_preview'] is Map
          ? Map<String, dynamic>.from(json['reaction_preview'] as Map)
          : null,
      type: json['type'],
      messageRequest: json['message_request'] == true,
    );
  }
}
