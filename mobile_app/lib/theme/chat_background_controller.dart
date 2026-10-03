import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ChatBackgroundController extends ChangeNotifier {
  ChatBackgroundController._();

  static final instance = ChatBackgroundController._();
  static const _lightKey = 'chatBackgroundLight';
  static const _darkKey = 'chatBackgroundDark';
  static const _lightCustomKey = 'chatBackgroundLightCustom';
  static const _darkCustomKey = 'chatBackgroundDarkCustom';
  static const _lightImageKey = 'chatBackgroundLightImage';
  static const _darkImageKey = 'chatBackgroundDarkImage';

  String _lightPreset = 'linen';
  String _darkPreset = 'graphite';
  Color _lightCustom = const Color(0xffe8f4ff);
  Color _darkCustom = const Color(0xff20242b);
  String? _lightImagePath;
  String? _darkImagePath;

  String presetFor(bool isDark) => isDark ? _darkPreset : _lightPreset;
  Color customColorFor(bool isDark) => isDark ? _darkCustom : _lightCustom;
  String? customImagePathFor(bool isDark) =>
      isDark ? _darkImagePath : _lightImagePath;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _lightPreset = prefs.getString(_lightKey) ?? _lightPreset;
    _darkPreset = prefs.getString(_darkKey) ?? _darkPreset;
    _lightCustom = Color(
      prefs.getInt(_lightCustomKey) ?? _lightCustom.toARGB32(),
    );
    _darkCustom = Color(prefs.getInt(_darkCustomKey) ?? _darkCustom.toARGB32());
    _lightImagePath = prefs.getString(_lightImageKey);
    _darkImagePath = prefs.getString(_darkImageKey);
    await _removeMissingImagePath(prefs, false);
    await _removeMissingImagePath(prefs, true);
  }

  Future<void> setPreset(bool isDark, String preset) async {
    if (isDark) {
      _darkPreset = preset;
    } else {
      _lightPreset = preset;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(isDark ? _darkKey : _lightKey, preset);
    notifyListeners();
  }

  Future<void> setCustomColor(bool isDark, Color color) async {
    if (isDark) {
      _darkCustom = color;
      _darkPreset = 'custom';
    } else {
      _lightCustom = color;
      _lightPreset = 'custom';
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      isDark ? _darkCustomKey : _lightCustomKey,
      color.toARGB32(),
    );
    await prefs.setString(isDark ? _darkKey : _lightKey, 'custom');
    notifyListeners();
  }

  Future<void> setCustomImage(bool isDark, File source) async {
    final directory = Directory(
      '${(await getApplicationDocumentsDirectory()).path}/chat_backgrounds',
    );
    await directory.create(recursive: true);
    final newPath =
        '${directory.path}/${isDark ? 'dark' : 'light'}_'
        '${DateTime.now().microsecondsSinceEpoch}.jpg';
    await source.copy(newPath);

    final previousPath = customImagePathFor(isDark);
    if (isDark) {
      _darkImagePath = newPath;
      _darkPreset = 'image';
    } else {
      _lightImagePath = newPath;
      _lightPreset = 'image';
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(isDark ? _darkImageKey : _lightImageKey, newPath);
    await prefs.setString(isDark ? _darkKey : _lightKey, 'image');
    if (previousPath != null && previousPath != newPath) {
      await File(previousPath).delete().catchError((_) => File(previousPath));
    }
    notifyListeners();
  }

  Future<void> _removeMissingImagePath(
    SharedPreferences prefs,
    bool isDark,
  ) async {
    final path = customImagePathFor(isDark);
    if (path == null || File(path).existsSync()) return;
    if (isDark) {
      _darkImagePath = null;
    } else {
      _lightImagePath = null;
    }
    await prefs.remove(isDark ? _darkImageKey : _lightImageKey);
  }

  Color backgroundColor(bool isDark) {
    return colorFor(presetFor(isDark), isDark, customColorFor(isDark));
  }

  static Color colorFor(String preset, bool isDark, Color customColor) {
    if (preset == 'custom') return customColor;
    if (preset == 'image') {
      return isDark ? const Color(0xff181a1f) : const Color(0xfff8fafc);
    }
    return switch (preset) {
      'paper' => const Color(0xfff7f3ec),
      'sky' => const Color(0xffeaf5ff),
      'mint' => const Color(0xffecf8f1),
      'midnight' => const Color(0xff101722),
      'plum' => const Color(0xff211827),
      _ => isDark ? const Color(0xff181a1f) : const Color(0xfff8fafc),
    };
  }
}

class ChatBackground extends StatelessWidget {
  final bool isDark;
  final String? preset;
  final Color? customColor;
  final String? customImagePath;

  const ChatBackground({
    super.key,
    required this.isDark,
    this.preset,
    this.customColor,
    this.customImagePath,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ChatBackgroundController.instance,
      builder: (_, _) {
        final controller = ChatBackgroundController.instance;
        final activePreset = preset ?? controller.presetFor(isDark);
        final activeImagePath =
            customImagePath ?? controller.customImagePathFor(isDark);
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: ChatBackgroundController.colorFor(
                activePreset,
                isDark,
                customColor ?? controller.customColorFor(isDark),
              ),
            ),
            if (activePreset == 'image' && activeImagePath != null)
              Image.file(File(activeImagePath), fit: BoxFit.cover),
            CustomPaint(
              painter: _ChatBackgroundPainter(
                color: ChatBackgroundController.colorFor(
                  activePreset,
                  isDark,
                  customColor ?? controller.customColorFor(isDark),
                ),
                preset: activePreset,
              ),
              child: const SizedBox.expand(),
            ),
          ],
        );
      },
    );
  }
}

class _ChatBackgroundPainter extends CustomPainter {
  final Color color;
  final String preset;

  const _ChatBackgroundPainter({required this.color, required this.preset});

  @override
  void paint(Canvas canvas, Size size) {
    if (preset == 'image') return;
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
    if (preset == 'custom') return;

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    if (preset == 'paper' || preset == 'linen') {
      stroke.color = Colors.white.withValues(alpha: 0.5);
      for (var y = -size.width; y < size.height; y += 34) {
        canvas.drawLine(
          Offset(0, y),
          Offset(size.width, y + size.width),
          stroke,
        );
      }
    } else if (preset == 'sky' || preset == 'mint') {
      stroke.color =
          (preset == 'sky' ? const Color(0xff83b7df) : const Color(0xff73bf9c))
              .withValues(alpha: 0.16);
      for (var x = 16.0; x < size.width; x += 42) {
        for (var y = 16.0; y < size.height; y += 42) {
          canvas.drawCircle(Offset(x, y), 3.5, stroke);
        }
      }
    } else {
      stroke.color = Colors.white.withValues(alpha: 0.055);
      for (var x = -size.height; x < size.width; x += 40) {
        canvas.drawLine(
          Offset(x, 0),
          Offset(x + size.height, size.height),
          stroke,
        );
      }
      for (var x = 0.0; x < size.width; x += 60) {
        canvas.drawCircle(Offset(x, 52), 18, stroke);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ChatBackgroundPainter old) =>
      old.color != color || old.preset != preset;
}
