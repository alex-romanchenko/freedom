import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';

class LanguageSelector extends StatelessWidget {
  final ValueChanged<String>? onChanged;

  const LanguageSelector({super.key, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final language = AppLanguageScope.of(context);

    return ListenableBuilder(
      listenable: language,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: ['en', 'uk', 'ru'].map((code) {
          final selected = language.code == code;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Semantics(
              button: true,
              selected: selected,
              label: 'Switch language to ${code.toUpperCase()}',
              child: Material(
                color: selected ? const Color(0xff2563eb) : Colors.white,
                shape: const CircleBorder(),
                elevation: selected ? 5 : 3,
                shadowColor: selected
                    ? const Color(0x552563eb)
                    : const Color(0x330f172a),
                clipBehavior: Clip.antiAlias,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: InkResponse(
                    onTap: () async {
                      await language.set(code);
                      onChanged?.call(code);
                    },
                    containedInkWell: true,
                    highlightShape: BoxShape.circle,
                    child: Center(
                      child: Text(
                        code == 'uk' ? 'UA' : code.toUpperCase(),
                        style: TextStyle(
                          color: selected
                              ? Colors.white
                              : const Color(0xff3f3f46),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
