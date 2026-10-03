import 'post_model.dart';
import 'profile_model.dart';

class ProfileFullModel {
  final ProfileModel user;
  final List<PostModel> posts;

  ProfileFullModel({
    required this.user,
    required this.posts,
  });

  factory ProfileFullModel.fromJson(Map<String, dynamic> json) {
    return ProfileFullModel(
      user: ProfileModel.fromJson(json['user']),
      posts: (json['posts'] as List? ?? [])
          .map((e) => PostModel.fromJson(e))
          .toList(),
    );
  }
}