import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';
import 'file_picker_sheet.dart';
import 'gallery_picker_sheet.dart';
import 'music_picker_sheet.dart';

enum AttachmentPickerTab { gallery, music, file }

class AttachmentPickerSheet extends StatefulWidget {
  const AttachmentPickerSheet({super.key});

  @override
  State<AttachmentPickerSheet> createState() => _AttachmentPickerSheetState();
}

class _AttachmentPickerSheetState extends State<AttachmentPickerSheet> {
  AttachmentPickerTab activeTab = AttachmentPickerTab.gallery;
  bool tabsVisible = true;
  bool allowDismiss = false;
  double activeScrollOffset = 0;
  int selectedMediaCount = 0;

  Future<bool> confirmDiscardSelection() async {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            backgroundColor: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            title: Text(context.tr('discard_attachment_title')),
            content: Text(context.tr('discard_attachment_message')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(context.tr('stay')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                style: FilledButton.styleFrom(
                  backgroundColor: isDark
                      ? const Color(0xff4a2025)
                      : const Color(0xffffe5e7),
                  foregroundColor: isDark
                      ? const Color(0xffff8b94)
                      : const Color(0xffc62828),
                  elevation: 0,
                ),
                child: Text(context.tr('discard')),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> handleDismissAttempt() async {
    if (selectedMediaCount == 0) {
      if (mounted) Navigator.pop(context);
      return;
    }

    if (!await confirmDiscardSelection() || !mounted) return;
    setState(() => allowDismiss = true);
    Navigator.pop(context);
  }

  void setTab(AttachmentPickerTab tab) {
    if (activeTab == tab) return;

    setState(() {
      activeTab = tab;
      tabsVisible = true;
      activeScrollOffset = 0;
      selectedMediaCount = 0;
    });
  }

  void handleScrollOffset(double offset) {
    activeScrollOffset = offset;
    if (selectedMediaCount > 0) return;

    final shouldShow = offset <= 12;
    if (tabsVisible == shouldShow) return;

    setState(() {
      tabsVisible = shouldShow;
    });
  }

  void handleGallerySelectionCount(int count) {
    selectedMediaCount = count;
    final shouldShow = count == 0 && activeScrollOffset <= 12;
    if (tabsVisible == shouldShow) return;

    setState(() {
      tabsVisible = shouldShow;
    });
  }

  Widget buildHandle(ColorScheme colors) {
    return Positioned(
      top: 10,
      left: 0,
      right: 0,
      child: Center(
        child: Container(
          width: 42,
          height: 4,
          decoration: BoxDecoration(
            color: colors.onSurface.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
    );
  }

  Widget buildTabButton({
    required AttachmentPickerTab tab,
    required IconData icon,
    required String label,
  }) {
    final colors = Theme.of(context).colorScheme;
    final active = activeTab == tab;

    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => setTab(tab),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active
                ? colors.primary.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 25,
                color: active ? colors.primary : colors.onSurface,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? colors.primary : colors.onSurface,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildTabs(ColorScheme colors) {
    return AnimatedSlide(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      offset: tabsVisible ? Offset.zero : const Offset(0, 1.15),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: tabsVisible ? 1 : 0,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(26),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.16),
                    blurRadius: 18,
                    offset: const Offset(0, 7),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  children: [
                    buildTabButton(
                      tab: AttachmentPickerTab.gallery,
                      icon: Icons.photo_library_outlined,
                      label: context.tr('gallery'),
                    ),
                    buildTabButton(
                      tab: AttachmentPickerTab.music,
                      icon: Icons.music_note_outlined,
                      label: context.tr('music'),
                    ),
                    buildTabButton(
                      tab: AttachmentPickerTab.file,
                      icon: Icons.insert_drive_file_outlined,
                      label: context.tr('file'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildActiveSheet() {
    const bottomPadding = 88.0;

    return switch (activeTab) {
      AttachmentPickerTab.gallery => GalleryPickerSheet(
        key: const PageStorageKey('attachment-gallery'),
        showHandle: false,
        bottomPadding: bottomPadding,
        onScrollOffsetChanged: handleScrollOffset,
        onSelectionCountChanged: handleGallerySelectionCount,
      ),
      AttachmentPickerTab.music => MusicPickerSheet(
        key: const PageStorageKey('attachment-music'),
        showHandle: false,
        bottomPadding: bottomPadding,
        onScrollOffsetChanged: handleScrollOffset,
      ),
      AttachmentPickerTab.file => FilePickerSheet(
        key: const PageStorageKey('attachment-file'),
        showHandle: false,
        bottomPadding: bottomPadding,
        onScrollOffsetChanged: handleScrollOffset,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return PopScope<Object?>(
      canPop: allowDismiss || selectedMediaCount == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) handleDismissAttempt();
      },
      child: Stack(
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeOutCubic,
            child: buildActiveSheet(),
          ),
          buildHandle(colors),
          Positioned(left: 0, right: 0, bottom: 0, child: buildTabs(colors)),
        ],
      ),
    );
  }
}
