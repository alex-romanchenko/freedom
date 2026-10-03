class PhotoModel {
  final int id;
  final int? userId;
  final String image;
  final String? description;
  final bool isLiked;
  final int likesCount;
  final bool isAvatar;

  PhotoModel({
    required this.id,
    this.userId,
    required this.image,
    this.description,
    this.isLiked = false,
    this.likesCount = 0,
    this.isAvatar = false,
  });

  factory PhotoModel.fromJson(Map<String, dynamic> json) {
    return PhotoModel(
      id: int.tryParse('${json['id']}') ?? 0,
      userId: int.tryParse('${json['user_id'] ?? ''}'),
      image: json['image'] ?? '',
      description: json['description'],
      isLiked: json['is_liked'] == true,
      likesCount: int.tryParse('${json['likes_count'] ?? 0}') ?? 0,
      isAvatar: json['is_avatar'] == true,
    );
  }
}
