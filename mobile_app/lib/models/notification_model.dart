class NotificationModel {
  final int id;
  final int? senderId;
  final String type;
  final int? entityId;
  final String? entityType;
  final String? text;
  final bool isRead;
  final DateTime createdAt;
  final String? username;
  final String? displayName;
  final String? avatar;
  final String? groupName;
  final String? groupAvatar;

  NotificationModel({
    required this.id,
    this.senderId,
    required this.type,
    this.entityId,
    this.entityType,
    this.text,
    required this.isRead,
    required this.createdAt,
    this.username,
    this.displayName,
    this.avatar,
    this.groupName,
    this.groupAvatar,
  });

  factory NotificationModel.fromJson(Map<String, dynamic> json) {
    return NotificationModel(
      id: int.tryParse('${json['id']}') ?? 0,
      senderId: int.tryParse('${json['sender_id'] ?? ''}'),
      type: json['type'] ?? '',
      entityId: int.tryParse('${json['entity_id'] ?? ''}'),
      entityType: json['entity_type'],
      text: json['text'],
      isRead: json['is_read'] == true,
      createdAt: DateTime.tryParse('${json['created_at']}') ?? DateTime.now(),
      username: json['username'],
      displayName: json['display_name'],
      avatar: json['avatar'],
      groupName: json['group_name'],
      groupAvatar: json['group_avatar'],
    );
  }
}
