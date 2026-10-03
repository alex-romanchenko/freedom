import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class UserSessionService {
  static final ValueNotifier<String> avatar = ValueNotifier<String>('');

  static Future<void> loadAvatar() async {
    final prefs = await SharedPreferences.getInstance();
    avatar.value = prefs.getString('avatar') ?? '';
  }

  static Future<void> setAvatar(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('avatar', value);
    avatar.value = value;
  }
}
