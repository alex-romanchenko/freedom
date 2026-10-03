import 'package:flutter/material.dart';

class ProfileSectionCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  const ProfileSectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.symmetric(vertical: 6),
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: isDark
            ? Color.alphaBlend(
                Colors.white.withValues(alpha: .055),
                colors.surface,
              )
            : colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: isDark
            ? Border.all(
                color: colors.onSurface.withValues(alpha: .11),
                width: .65,
              )
            : null,
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: .34)
                : const Color(0x2864748b),
            blurRadius: isDark ? 14 : 16,
            spreadRadius: -2,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }
}

List<BoxShadow> profileActionShadows(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return isDark
      ? const [
          BoxShadow(
            color: Color(0xa6000000),
            blurRadius: 14,
            spreadRadius: -2,
            offset: Offset(0, 6),
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x2964748b),
            blurRadius: 14,
            spreadRadius: -2,
            offset: Offset(0, 6),
          ),
        ];
}

Color profileActionBackground(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return isDark
      ? const Color(0xff2a2a2a)
      : Theme.of(context).colorScheme.surface;
}

Color profileActionForeground(BuildContext context) =>
    Theme.of(context).colorScheme.primary;
