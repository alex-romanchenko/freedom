import 'package:flutter/material.dart';

class IdentityColors {
  static const List<Color> _backgrounds = [
    Color(0xff2563eb),
    Color(0xff0f766e),
    Color(0xff7c3aed),
    Color(0xffbe123c),
    Color(0xffb45309),
    Color(0xff0369a1),
    Color(0xff4d7c0f),
    Color(0xffc2410c),
    Color(0xff6d28d9),
    Color(0xff047857),
  ];

  static int _index(String seed) {
    var hash = 0;
    for (final unit in seed.toLowerCase().codeUnits) {
      hash = ((hash * 31) + unit) & 0x7fffffff;
    }
    return hash % _backgrounds.length;
  }

  static Color avatarBackground(String seed) => _backgrounds[_index(seed)];

  static const Color avatarForeground = Colors.white;

  static Color nameColor(BuildContext context, String seed) {
    final base = _backgrounds[_index(seed)];
    return Theme.of(context).brightness == Brightness.dark
        ? Color.lerp(base, Colors.white, 0.32)!
        : Color.lerp(base, Colors.black, 0.12)!;
  }
}
