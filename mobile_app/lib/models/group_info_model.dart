class GroupMemberModel {
  final int id;
  final String? username;
  final String? displayName;
  final String? avatar;
  final DateTime? lastSeen;
  final String? role;

  GroupMemberModel({
    required this.id,
    this.username,
    this.displayName,
    this.avatar,
    this.lastSeen,
    this.role,
  });

  factory GroupMemberModel.fromJson(Map<String, dynamic> json) {
    final rawLastSeen = json['last_seen'] ?? json['lastSeen'];

    return GroupMemberModel(
      id: int.tryParse('${json['id']}') ?? 0,
      username: json['username'],
      displayName: json['display_name'],
      avatar: json['avatar'],
      lastSeen: rawLastSeen == null
          ? null
          : DateTime.tryParse(rawLastSeen.toString()),
      role: json['role'],
    );
  }
}

class GroupInfoModel {
  final int id;
  final String groupName;
  final String? groupAvatar;
  final int adminId;
  final List<GroupMemberModel> members;
  final bool notificationsMuted;

  GroupInfoModel({
    required this.id,
    required this.groupName,
    this.groupAvatar,
    required this.adminId,
    required this.members,
    this.notificationsMuted = false,
  });

  factory GroupInfoModel.fromJson(Map<String, dynamic> json) {
    final members = json['members'];

    return GroupInfoModel(
      id: int.tryParse('${json['id']}') ?? 0,
      groupName: json['group_name'] ?? '',
      groupAvatar: json['group_avatar'],
      adminId: int.tryParse('${json['admin_id']}') ?? 0,
      notificationsMuted: json['notifications_muted'] == true,
      members: members is List
          ? members
                .map(
                  (item) => GroupMemberModel.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .toList()
          : [],
    );
  }
}
