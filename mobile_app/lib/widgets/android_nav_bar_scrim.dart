import 'package:flutter/material.dart';

class AndroidNavBarScrim extends StatelessWidget {
  const AndroidNavBarScrim({super.key});

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    if (bottomInset <= 0) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          height: bottomInset,
          color: isDark
              ? Colors.black.withValues(alpha: 0.72)
              : Colors.white.withValues(alpha: 0.82),
        ),
      ),
    );
  }
}
