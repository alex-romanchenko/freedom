class PostLikeUserModel {
  final int id;
  final String username;
  final String displayName;
  final String? avatar;
  final bool isFollowing;

  const PostLikeUserModel({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatar,
    this.isFollowing = false,
  });

  factory PostLikeUserModel.fromJson(Map<String, dynamic> json) {
    return PostLikeUserModel(
      id: int.tryParse('${json['id']}') ?? 0,
      username: '${json['username'] ?? ''}',
      displayName: '${json['display_name'] ?? json['username'] ?? ''}',
      avatar: json['avatar']?.toString(),
      isFollowing: json['is_following'] == true,
    );
  }

  PostLikeUserModel copyWith({bool? isFollowing}) {
    return PostLikeUserModel(
      id: id,
      username: username,
      displayName: displayName,
      avatar: avatar,
      isFollowing: isFollowing ?? this.isFollowing,
    );
  }
}
