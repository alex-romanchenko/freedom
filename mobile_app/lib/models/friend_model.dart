class FriendModel {
  final int id;
  final String? username;
  final String? displayName;
  final String? avatar;
  final DateTime? lastSeen;
  final bool isFollowing;
  final bool seenByFollowing;
  final int mutualFriendsCount;
  final List<FriendModel> mutualFriends;

  FriendModel({
    required this.id,
    this.username,
    this.displayName,
    this.avatar,
    this.lastSeen,
    this.isFollowing = false,
    this.seenByFollowing = true,
    this.mutualFriendsCount = 0,
    this.mutualFriends = const [],
  });

  factory FriendModel.fromJson(Map<String, dynamic> json) {
    return FriendModel(
      id: int.tryParse('${json['id']}') ?? 0,
      username: json['username'],
      displayName: json['display_name'],
      avatar: json['avatar'],
      lastSeen: json['last_seen'] == null
          ? null
          : DateTime.tryParse(json['last_seen'].toString())?.toLocal(),
      isFollowing: json['is_following'] == true,
      seenByFollowing: json['seen_by_following'] != false,
      mutualFriendsCount:
          int.tryParse('${json['mutual_friends_count'] ?? 0}') ?? 0,
      mutualFriends: (json['mutual_friends'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .take(3)
          .map(FriendModel.fromJson)
          .toList(growable: false),
    );
  }
}
