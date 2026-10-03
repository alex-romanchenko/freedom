class PostCommentModel {
  final int id;
  final int userId;
  final String text;
  final String? username;
  final String? displayName;
  final String? avatar;
  final int? parentCommentId;
  final String? replyToUsername;
  final String? replyToDisplayName;

  PostCommentModel({
    required this.id,
    required this.userId,
    required this.text,
    this.username,
    this.displayName,
    this.avatar,
    this.parentCommentId,
    this.replyToUsername,
    this.replyToDisplayName,
  });

  factory PostCommentModel.fromJson(Map<String, dynamic> json) {
    return PostCommentModel(
      id: int.tryParse('${json['id']}') ?? 0,
      userId: int.tryParse('${json['user_id']}') ?? 0,
      text: json['text'] ?? '',
      username: json['username'],
      displayName: json['display_name'],
      avatar: json['avatar'],
      parentCommentId: int.tryParse('${json['parent_comment_id']}'),
      replyToUsername: json['reply_to_username'],
      replyToDisplayName: json['reply_to_display_name'],
    );
  }

  bool get isReply => parentCommentId != null;

  String get replyToName => replyToDisplayName ?? replyToUsername ?? '';
}
