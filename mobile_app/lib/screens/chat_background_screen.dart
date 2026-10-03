import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../localization/app_localizations.dart';
import '../services/bottom_nav_visibility_service.dart';
import '../theme/chat_background_controller.dart';

class ChatBackgroundScreen extends StatefulWidget {
  const ChatBackgroundScreen({super.key});

  @override
  State<ChatBackgroundScreen> createState() => _ChatBackgroundScreenState();
}

class _ChatBackgroundScreenState extends State<ChatBackgroundScreen> {
  late bool isDark;
  late Color customColor;
  late String selectedPreset;
  String? customImagePath;
  bool customImageChanged = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    BottomNavVisibilityService.hide();
  }

  @override
  void dispose() {
    BottomNavVisibilityService.show();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      isDark = Theme.of(context).brightness == Brightness.dark;
      customColor = ChatBackgroundController.instance.customColorFor(isDark);
      selectedPreset = ChatBackgroundController.instance.presetFor(isDark);
      customImagePath = ChatBackgroundController.instance.customImagePathFor(
        isDark,
      );
      _initialized = true;
    }
  }

  List<_BackgroundOption> get options => isDark
      ? [
          _BackgroundOption(
            'graphite',
            const Color(0xff181a1f),
            labels['graphite']!,
          ),
          _BackgroundOption(
            'midnight',
            const Color(0xff101722),
            labels['midnight']!,
          ),
        ]
      : [
          _BackgroundOption('linen', const Color(0xfff8fafc), labels['linen']!),
          _BackgroundOption('paper', const Color(0xfff7f3ec), labels['paper']!),
        ];

  void selectColor(Color color) {
    setState(() {
      customColor = color;
      selectedPreset = 'custom';
    });
  }

  Future<void> pickCustomBackground() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 92,
    );
    if (image == null || !mounted) return;

    setState(() {
      customImagePath = image.path;
      customImageChanged = true;
      selectedPreset = 'image';
    });
  }

  Map<String, String> get labels => switch (AppLanguageScope.of(context).code) {
    'uk' => const {
      'title': 'Фон чату',
      'save': 'Зберегти',
      'themes': 'Теми фону',
      'custom': 'Власний колір',
      'color': 'Оберіть колір',
      'hint': 'Створіть свій колір повзунками.',
      'preview': 'Попередній перегляд',
      'message': 'Повідомлення',
      'linen': 'Льон',
      'paper': 'Папір',
      'sky': 'Небо',
      'graphite': 'Графіт',
      'midnight': 'Північ',
      'plum': 'Слива',
    },
    'ru' => const {
      'title': 'Фон чата',
      'save': 'Сохранить',
      'themes': 'Темы фона',
      'custom': 'Свой цвет',
      'color': 'Выберите цвет',
      'hint': 'Создайте свой цвет с помощью ползунков.',
      'preview': 'Предпросмотр',
      'message': 'Сообщение',
      'linen': 'Лён',
      'paper': 'Бумага',
      'sky': 'Небо',
      'graphite': 'Графит',
      'midnight': 'Полночь',
      'plum': 'Слива',
    },
    _ => const {
      'title': 'Chat background',
      'save': 'Save',
      'themes': 'Background themes',
      'custom': 'Custom color',
      'color': 'Choose your color',
      'hint': 'Create your own color with the sliders.',
      'preview': 'Preview',
      'message': 'Message',
      'linen': 'Linen',
      'paper': 'Paper',
      'sky': 'Sky',
      'graphite': 'Graphite',
      'midnight': 'Midnight',
      'plum': 'Plum',
    },
  };

  Future<void> save() async {
    final controller = ChatBackgroundController.instance;
    if (selectedPreset == 'image' &&
        customImageChanged &&
        customImagePath != null) {
      await controller.setCustomImage(isDark, File(customImagePath!));
    } else if (selectedPreset == 'custom') {
      await controller.setCustomColor(isDark, customColor);
    } else {
      await controller.setPreset(isDark, selectedPreset);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final strings = labels;
    return Scaffold(
      appBar: AppBar(
        title: Text(strings['title']!),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton(
              onPressed: save,
              style: TextButton.styleFrom(
                backgroundColor: isDark
                    ? const Color(0xff303030)
                    : const Color(0xffe5e7eb),
                foregroundColor: isDark
                    ? Colors.white
                    : const Color(0xff111827),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
              child: Text(
                strings['save']!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: _buildPreview(colors, strings),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                Text(
                  strings['themes']!,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 2,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.35,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    for (final option in options)
                      _BackgroundTile(
                        option: option,
                        selected: selectedPreset == option.id,
                        isDark: isDark,
                        onTap: () => setState(() => selectedPreset = option.id),
                      ),
                    _CustomBackgroundTile(
                      imagePath: customImagePath,
                      label: _customBackgroundLabel(),
                      selected: selectedPreset == 'image',
                      onSelect: () => setState(() => selectedPreset = 'image'),
                      onChooseImage: pickCustomBackground,
                    ),
                    _BackgroundTile(
                      option: _BackgroundOption(
                        'custom',
                        customColor,
                        strings['custom']!,
                      ),
                      selected: selectedPreset == 'custom',
                      isDark: isDark,
                      onTap: () => setState(() => selectedPreset = 'custom'),
                    ),
                  ],
                ),
                const SizedBox(height: 26),
                Text(
                  strings['color']!,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  strings['hint']!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                _ColorEditor(color: customColor, onChanged: selectColor),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreview(ColorScheme colors, Map<String, String> strings) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings['preview']!,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              height: 150,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ChatBackground(
                      isDark: isDark,
                      preset: selectedPreset,
                      customColor: customColor,
                      customImagePath: customImagePath,
                    ),
                  ),
                  Align(
                    alignment: const Alignment(-0.55, -0.35),
                    child: _previewBubble(colors.surface, strings['message']!),
                  ),
                  Align(
                    alignment: const Alignment(0.55, 0.4),
                    child: _previewBubble(
                      const Color(0xff1f5139),
                      strings['message']!,
                      textColor: const Color(0xfffafafa),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );

  String _customBackgroundLabel() =>
      switch (AppLanguageScope.of(context).code) {
        'uk' => '\u0412\u043b\u0430\u0441\u043d\u0438\u0439 \u0444\u043e\u043d',
        'ru' => '\u0421\u0432\u043e\u0439 \u0444\u043e\u043d',
        _ => 'Custom background',
      };

  Widget _previewBubble(Color color, String text, {Color? textColor}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(text, style: TextStyle(color: textColor)),
      );
}

class _BackgroundOption {
  final String id;
  final Color color;
  final String label;
  const _BackgroundOption(this.id, this.color, this.label);
}

class _BackgroundTile extends StatelessWidget {
  final _BackgroundOption option;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;
  const _BackgroundTile({
    required this.option,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: Ink(
      decoration: BoxDecoration(
        color: option.color,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected
              ? Theme.of(context).colorScheme.primary
              : Colors.transparent,
          width: 3,
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: ChatBackgroundPreview(color: option.color, id: option.id),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.35),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(13),
                ),
              ),
              child: Text(
                option.label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (selected)
            const Positioned(
              top: 8,
              right: 8,
              child: CircleAvatar(
                radius: 12,
                child: Icon(Icons.check, size: 17),
              ),
            ),
        ],
      ),
    ),
  );
}

class _CustomBackgroundTile extends StatelessWidget {
  final String? imagePath;
  final String label;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onChooseImage;

  const _CustomBackgroundTile({
    required this.imagePath,
    required this.label,
    required this.selected,
    required this.onSelect,
    required this.onChooseImage,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onSelect,
    borderRadius: BorderRadius.circular(16),
    child: Ink(
      decoration: BoxDecoration(
        color: const Color(0xff20242b),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected
              ? Theme.of(context).colorScheme.primary
              : Colors.transparent,
          width: 3,
        ),
      ),
      child: Stack(
        children: [
          if (imagePath != null)
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Image.file(File(imagePath!), fit: BoxFit.cover),
              ),
            )
          else
            const Center(
              child: Icon(
                Icons.add_photo_alternate_outlined,
                color: Colors.white70,
                size: 38,
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onChooseImage,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(13),
                  ),
                ),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          if (selected)
            const Positioned(
              top: 8,
              right: 8,
              child: CircleAvatar(
                radius: 12,
                child: Icon(Icons.check, size: 17),
              ),
            ),
        ],
      ),
    ),
  );
}

class ChatBackgroundPreview extends StatelessWidget {
  final Color color;
  final String id;
  const ChatBackgroundPreview({
    super.key,
    required this.color,
    required this.id,
  });
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ChatPreviewPainter(color, id),
    child: const SizedBox.expand(),
  );
}

class _ChatPreviewPainter extends CustomPainter {
  final Color color;
  final String id;
  const _ChatPreviewPainter(this.color, this.id);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
    final p = Paint()
      ..color = Colors.white.withValues(alpha: id == 'custom' ? 0 : 0.15);
    for (var x = 10.0; x < size.width; x += 28) {
      for (var y = 10.0; y < size.height; y += 28) {
        canvas.drawCircle(Offset(x, y), 2, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ChatPreviewPainter old) =>
      old.color != color || old.id != id;
}

class _ColorEditor extends StatefulWidget {
  final Color color;
  final ValueChanged<Color> onChanged;
  const _ColorEditor({required this.color, required this.onChanged});
  @override
  State<_ColorEditor> createState() => _ColorEditorState();
}

class _ColorEditorState extends State<_ColorEditor> {
  late HSVColor hsv;
  @override
  void initState() {
    super.initState();
    hsv = HSVColor.fromColor(widget.color);
  }

  void update(HSVColor value) {
    setState(() => hsv = value);
    widget.onChanged(value.toColor());
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      children: [
        Container(
          height: 38,
          decoration: BoxDecoration(
            color: hsv.toColor(),
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        Slider(
          value: hsv.hue,
          min: 0,
          max: 360,
          onChanged: (v) => update(hsv.withHue(v)),
        ),
        Slider(
          value: hsv.saturation,
          min: 0.05,
          max: 1,
          onChanged: (v) => update(hsv.withSaturation(v)),
        ),
        Slider(
          value: hsv.value,
          min: 0.08,
          max: 1,
          onChanged: (v) => update(hsv.withValue(v)),
        ),
      ],
    ),
  );
}
