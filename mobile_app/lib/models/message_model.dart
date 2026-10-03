class MessageReactionUserModel {
  final int id;
  final String? username;
  final String? displayName;
  final String? avatar;
  final DateTime? createdAt;

  const MessageReactionUserModel({
    required this.id,
    this.username,
    this.displayName,
    this.avatar,
    this.createdAt,
  });

  factory MessageReactionUserModel.fromJson(Map<String, dynamic> json) {
    final rawCreatedAt = json['created_at'];
    return MessageReactionUserModel(
      id: int.tryParse('${json['user_id'] ?? json['id'] ?? 0}') ?? 0,
      username: json['username']?.toString(),
      displayName: json['display_name']?.toString(),
      avatar: json['avatar']?.toString(),
      createdAt: rawCreatedAt == null
          ? null
          : DateTime.tryParse(rawCreatedAt.toString())?.toLocal(),
    );
  }

  Map<String, dynamic> toJson() => {
    'user_id': id,
    'username': username,
    'display_name': displayName,
    'avatar': avatar,
    'created_at': createdAt?.toUtc().toIso8601String(),
  };
}

class MessageReactionModel {
  final String reaction;
  final int count;
  final bool reactedByMe;
  final List<MessageReactionUserModel> users;

  MessageReactionModel({
    required this.reaction,
    required this.count,
    required this.reactedByMe,
    this.users = const [],
  });

  factory MessageReactionModel.fromJson(Map<String, dynamic> json) {
    return MessageReactionModel(
      reaction: '${json['reaction'] ?? ''}',
      count: int.tryParse('${json['count'] ?? 0}') ?? 0,
      reactedByMe: json['reacted_by_me'] == true,
      users: (json['users'] is List)
          ? (json['users'] as List)
                .whereType<Map>()
                .map(
                  (item) => MessageReactionUserModel.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .toList()
          : const [],
    );
  }
}

class CallEventInfo {
  final String status;
  final int callerId;
  final int receiverId;
  final int durationSeconds;
  final bool isVideo;

  const CallEventInfo({
    required this.status,
    required this.callerId,
    required this.receiverId,
    required this.durationSeconds,
    required this.isVideo,
  });

  bool isOutgoingFor(int? userId) => userId != null && callerId == userId;
  bool isIncomingFor(int? userId) => userId != null && receiverId == userId;

  static CallEventInfo? tryParse(String text) {
    if (!text.startsWith('CALL_EVENT|')) return null;

    final parts = text.split('|');
    if (parts.length < 6) return null;

    final callerId = int.tryParse(parts[2]);
    final receiverId = int.tryParse(parts[3]);
    if (callerId == null || receiverId == null) return null;

    return CallEventInfo(
      status: parts[1],
      callerId: callerId,
      receiverId: receiverId,
      durationSeconds: int.tryParse(parts[4]) ?? 0,
      isVideo: parts[5] == 'video',
    );
  }
}

class MessageModel {
  final int id;
  final int senderId;

  final String text;
  final String status;
  final String? clientMessageId;
  final String? mediaBatchId;

  final String? username;
  final String? displayName;
  final String? avatar;

  final String? image;
  final String? video;
  final double? videoAspectRatio;
  final String? audio;
  final String? file;
  final String? fileName;
  final String? fileMime;
  final int fileSize;

  final int audioDuration;
  final List<MessageReactionModel> reactions;

  final DateTime createdAt;

  MessageModel({
    required this.id,
    required this.senderId,
    required this.text,
    required this.status,
    required this.createdAt,
    this.clientMessageId,
    this.mediaBatchId,
    this.username,
    this.displayName,
    this.avatar,
    this.image,
    this.video,
    this.videoAspectRatio,
    this.audio,
    this.file,
    this.fileName,
    this.fileMime,
    this.fileSize = 0,
    required this.audioDuration,
    this.reactions = const [],
  });

  factory MessageModel.fromJson(Map<String, dynamic> json) {
    return MessageModel(
      id: json['id'],
      senderId: json['sender_id'],
      text: json['text'] ?? '',
      status: json['status'] ?? 'sent',
      clientMessageId: json['client_message_id']?.toString(),
      mediaBatchId: json['media_batch_id']?.toString(),

      username: json['username'],
      displayName: json['display_name'],
      avatar: json['avatar'],

      image: json['image'],
      video: json['video'],
      videoAspectRatio: double.tryParse('${json['video_aspect_ratio'] ?? ''}'),
      audio: json['audio'],
      file: json['file'],
      fileName: json['file_name'],
      fileMime: json['file_mime'],
      fileSize: int.tryParse('${json['file_size'] ?? 0}') ?? 0,

      audioDuration: json['audio_duration'] ?? 0,
      reactions: (json['reactions'] is List)
          ? (json['reactions'] as List)
                .whereType<Map>()
                .map(
                  (item) => MessageReactionModel.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .toList()
          : const [],

      createdAt: DateTime.parse(json['created_at']).toLocal(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'sender_id': senderId,
    'text': text,
    'status': status,
    'client_message_id': clientMessageId,
    'media_batch_id': mediaBatchId,
    'username': username,
    'display_name': displayName,
    'avatar': avatar,
    'image': image,
    'video': video,
    'video_aspect_ratio': videoAspectRatio,
    'audio': audio,
    'file': file,
    'file_name': fileName,
    'file_mime': fileMime,
    'file_size': fileSize,
    'audio_duration': audioDuration,
    'reactions': reactions
        .map(
          (item) => {
            'reaction': item.reaction,
            'count': item.count,
            'reacted_by_me': item.reactedByMe,
            'users': item.users.map((user) => user.toJson()).toList(),
          },
        )
        .toList(),
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  MessageModel copyWith({
    String? text,
    String? status,
    List<MessageReactionModel>? reactions,
  }) {
    return MessageModel(
      id: id,
      senderId: senderId,
      text: text ?? this.text,
      status: status ?? this.status,
      createdAt: createdAt,
      clientMessageId: clientMessageId,
      mediaBatchId: mediaBatchId,
      username: username,
      displayName: displayName,
      avatar: avatar,
      image: image,
      video: video,
      videoAspectRatio: videoAspectRatio,
      audio: audio,
      file: file,
      fileName: fileName,
      fileMime: fileMime,
      fileSize: fileSize,
      audioDuration: audioDuration,
      reactions: reactions ?? this.reactions,
    );
  }
}
