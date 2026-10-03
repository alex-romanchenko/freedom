class PostModel {
  final int id;
  final int? userId;
  final String text;
  final String? image;
  final String? video;
  final String? username;
  final String? displayName;
  final String? avatar;
  final bool isLiked;
  final int likesCount;
  final int commentsCount;
  final DateTime? createdAt;

  PostModel({
    required this.id,
    this.userId,
    required this.text,
    this.image,
    this.video,
    this.username,
    this.displayName,
    this.avatar,
    required this.isLiked,
    required this.likesCount,
    required this.commentsCount,
    this.createdAt,
  });

  factory PostModel.fromJson(Map<String, dynamic> json) {
    return PostModel(
      id: int.tryParse('${json['id']}') ?? 0,
      userId: int.tryParse('${json['user_id'] ?? ''}'),
      text: json['text'] ?? '',
      image: json['image'],
      video: json['video'],
      username: json['username'],
      displayName: json['display_name'],
      avatar: json['avatar'],
      isLiked: json['is_liked'] == true,
      likesCount: int.tryParse('${json['likes_count'] ?? 0}') ?? 0,
      commentsCount: int.tryParse('${json['comments_count'] ?? 0}') ?? 0,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'])
          : null,
    );
  }
}
