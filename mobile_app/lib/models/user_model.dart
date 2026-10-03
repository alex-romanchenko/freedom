class UserModel {
  final int id;
  final String username;
  final String email;
  final String? displayName;
  final String? avatar;
  final String? language;

  UserModel({
    required this.id,
    required this.username,
    required this.email,
    this.displayName,
    this.avatar,
    this.language,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id'],
      username: json['username'] ?? '',
      email: json['email'] ?? '',
      displayName: json['displayName'] ?? json['display_name'],
      avatar: json['avatar'],
      language: json['language'],
    );
  }
}
