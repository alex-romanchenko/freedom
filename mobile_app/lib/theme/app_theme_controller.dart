import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppThemeController extends ChangeNotifier {
  AppThemeController._();

  static final AppThemeController instance = AppThemeController._();
  static const _preferenceKey = 'darkMode';

  bool _darkMode = false;
  bool get darkMode => _darkMode;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _darkMode = prefs.getBool(_preferenceKey) ?? false;
  }

  Future<void> toggle() async {
    _darkMode = !_darkMode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_preferenceKey, _darkMode);
    notifyListeners();
  }
}

class AppThemeScope extends InheritedNotifier<AppThemeController> {
  const AppThemeScope({
    super.key,
    required super.notifier,
    required super.child,
  });

  static AppThemeController of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<AppThemeScope>()
            ?.notifier ??
        AppThemeController.instance;
  }
}
