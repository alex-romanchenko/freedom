class GroupMemberAddedEvent {
  static const String prefix = 'GROUP_MEMBER_ADDED|';

  final int userId;
  final String username;
  final String displayName;

  const GroupMemberAddedEvent({
    required this.userId,
    required this.username,
    required this.displayName,
  });

  String get name => displayName.trim().isNotEmpty ? displayName : username;

  static GroupMemberAddedEvent? tryParse(String? text) {
    if (text == null || !text.startsWith(prefix)) return null;

    final parts = text.split('|');
    if (parts.length < 4) return null;

    final userId = int.tryParse(parts[1]);
    if (userId == null) return null;

    try {
      return GroupMemberAddedEvent(
        userId: userId,
        username: Uri.decodeComponent(parts[2]),
        displayName: Uri.decodeComponent(parts[3]),
      );
    } catch (_) {
      return null;
    }
  }
}
