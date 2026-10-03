import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';
import '../services/audio_playback_service.dart';

class PlaylistModeButton extends StatelessWidget {
  final AudioPlaybackService player;
  final Color activeColor;
  final bool enabled;

  const PlaylistModeButton({
    super.key,
    required this.player,
    this.activeColor = const Color(0xff257bf5),
    this.enabled = true,
  });

  String _label(String uk, String ru, String en) =>
      switch (AppLanguage.instance.code) {
        'uk' => uk,
        'ru' => ru,
        _ => en,
      };

  String _modeLabel(PlaylistPlaybackMode mode) => switch (mode) {
    PlaylistPlaybackMode.normal => _label(
      'Звичайний порядок',
      'Обычный порядок',
      'Normal order',
    ),
    PlaylistPlaybackMode.repeatTrack => _label(
      'Повторювати трек',
      'Повторять трек',
      'Repeat track',
    ),
    PlaylistPlaybackMode.stopAfterTrack => _label(
      'Зупиняти після треку',
      'Останавливать после трека',
      'Stop after track',
    ),
    PlaylistPlaybackMode.shuffle => _label(
      'Перемішати список',
      'Перемешать список',
      'Shuffle playlist',
    ),
  };

  IconData _icon(PlaylistPlaybackMode mode) => switch (mode) {
    PlaylistPlaybackMode.normal => Icons.repeat,
    PlaylistPlaybackMode.repeatTrack => Icons.repeat_one,
    PlaylistPlaybackMode.stopAfterTrack => Icons.stop_circle_outlined,
    PlaylistPlaybackMode.shuffle => Icons.shuffle,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = player.playlistPlaybackMode;
    final menuColor = theme.brightness == Brightness.dark
        ? const Color(0xff242424)
        : Colors.white;
    const modes = [
      PlaylistPlaybackMode.normal,
      PlaylistPlaybackMode.repeatTrack,
      PlaylistPlaybackMode.stopAfterTrack,
      PlaylistPlaybackMode.shuffle,
    ];

    return PopupMenuButton<PlaylistPlaybackMode>(
      enabled: enabled,
      tooltip: _modeLabel(current),
      color: menuColor,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      position: PopupMenuPosition.over,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      icon: Icon(
        _icon(current),
        color: !enabled
            ? colors.onSurface.withValues(alpha: .32)
            : colors.onSurface,
      ),
      onSelected: player.setPlaylistPlaybackMode,
      itemBuilder: (_) => [
        for (final mode in modes)
          PopupMenuItem(
            value: mode,
            child: Row(
              children: [
                Icon(
                  _icon(mode),
                  color: mode == current ? activeColor : colors.onSurface,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _modeLabel(mode),
                    style: TextStyle(
                      color: mode == current ? activeColor : colors.onSurface,
                      fontWeight: mode == current
                          ? FontWeight.w800
                          : FontWeight.w500,
                    ),
                  ),
                ),
                if (mode == current)
                  Icon(Icons.check, color: activeColor, size: 19),
              ],
            ),
          ),
      ],
    );
  }
}
