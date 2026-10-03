class ProfileModel {
  final int id;
  final String username;
  final String? email;
  final String? displayName;
  final String? avatar;
  final String? headerImage;
  final String? firstName;
  final String? lastName;
  final String? birthDate;
  final String? city;
  final String? country;
  final String? gender;
  final bool isFollowing;

  ProfileModel({
    required this.id,
    required this.username,
    this.email,
    this.displayName,
    this.avatar,
    this.headerImage,
    this.firstName,
    this.lastName,
    this.birthDate,
    this.city,
    this.country,
    this.gender,
    this.isFollowing = false,
  });

  factory ProfileModel.fromJson(Map<String, dynamic> json) {
    return ProfileModel(
      id: int.tryParse('${json['id']}') ?? 0,
      username: json['username'] ?? '',
      email: json['email'],
      displayName: json['displayName'] ?? json['display_name'],
      avatar: json['avatar'],
      headerImage: json['headerImage'] ?? json['header_image'],
      firstName: json['firstName'] ?? json['first_name'],
      lastName: json['lastName'] ?? json['last_name'],
      birthDate: json['birthDate'] ?? json['birth_date'],
      city: json['city'],
      country: json['country'],
      gender: json['gender'],
      isFollowing: json['is_following'] == true,
    );
  }
}