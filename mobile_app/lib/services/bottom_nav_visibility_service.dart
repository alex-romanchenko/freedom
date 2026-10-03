import 'package:flutter/foundation.dart';

class BottomNavVisibilityService {
  static final ValueNotifier<bool> visible = ValueNotifier<bool>(true);

  static void hide() {
    visible.value = false;
  }

  static void show() {
    visible.value = true;
  }

  static void reset() {
    visible.value = true;
  }
}
