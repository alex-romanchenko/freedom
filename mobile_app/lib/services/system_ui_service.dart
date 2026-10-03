import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class SystemUiService {
  const SystemUiService._();

  static bool _playerOverlayActive = false;
  static bool _playerOverlayDark = false;
  static final ValueNotifier<int> _overlayRevision = ValueNotifier<int>(0);

  static ValueListenable<int> get overlayRevision => _overlayRevision;

  static SystemUiOverlayStyle styleForTheme({required bool isDark}) {
    return SystemUiOverlayStyle(
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
  }

  static void applyTheme({required bool isDark}) {
    SystemChrome.setSystemUIOverlayStyle(activeStyle(isDark: isDark));
  }

  static SystemUiOverlayStyle activeStyle({required bool isDark}) =>
      _playerOverlayActive
      ? styleForPlayer(isDark: _playerOverlayDark)
      : styleForTheme(isDark: isDark);

  static SystemUiOverlayStyle styleForPlayer({required bool isDark}) {
    return SystemUiOverlayStyle(
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
  }

  static void beginPlayerOverlay({required bool isDark}) {
    final changed = !_playerOverlayActive || _playerOverlayDark != isDark;
    _playerOverlayActive = true;
    _playerOverlayDark = isDark;
    if (changed) _overlayRevision.value++;
    SystemChrome.setSystemUIOverlayStyle(styleForPlayer(isDark: isDark));
  }

  static void applyPlayer({required bool isDark}) {
    _playerOverlayDark = isDark;
    SystemChrome.setSystemUIOverlayStyle(styleForPlayer(isDark: isDark));
  }

  static void endPlayerOverlay({required bool isDark}) {
    _playerOverlayActive = false;
    _overlayRevision.value++;
    SystemChrome.setSystemUIOverlayStyle(styleForTheme(isDark: isDark));
  }

  static void applyMediaOverlay() {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
    );
  }
}
