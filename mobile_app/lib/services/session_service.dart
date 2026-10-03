import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'socket_service.dart';

class UnauthorizedException implements Exception {
  final String message;

  const UnauthorizedException([this.message = 'Session expired']);

  @override
  String toString() => message;
}

class SessionService {
  SessionService._();

  static final ValueNotifier<int> authExpiredSignal = ValueNotifier<int>(0);
  static bool _handlingExpiredSession = false;

  static bool isUnauthorizedStatus(int statusCode) => statusCode == 401;

  static Future<void> clearLocalSession() async {
    final prefs = await SharedPreferences.getInstance();

    final language = prefs.getString('appLanguage');
    final darkMode = prefs.getBool('darkMode');
    final requestedFullScreenIntentPermission = prefs.getBool(
      'requestedFullScreenIntentPermission',
    );
    final welcomeCompleted = prefs.getBool('welcomeCompleted');

    await prefs.clear();

    if (language != null) {
      await prefs.setString('appLanguage', language);
    }
    if (darkMode != null) {
      await prefs.setBool('darkMode', darkMode);
    }
    if (requestedFullScreenIntentPermission != null) {
      await prefs.setBool(
        'requestedFullScreenIntentPermission',
        requestedFullScreenIntentPermission,
      );
    }
    if (welcomeCompleted != null) {
      await prefs.setBool('welcomeCompleted', welcomeCompleted);
    }
  }

  static Future<void> expireSession() async {
    if (_handlingExpiredSession) return;
    _handlingExpiredSession = true;

    try {
      await clearLocalSession();
      SocketService.instance.disconnect();
      authExpiredSignal.value++;
    } finally {
      _handlingExpiredSession = false;
    }
  }
}
