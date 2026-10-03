import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';
import '../services/audio_playback_service.dart';

String _pitchToneNumber(int semitones) {
  final tones = semitones / 2;
  final value = tones == tones.roundToDouble()
      ? tones.toInt().toString()
      : tones.toStringAsFixed(1);
  return semitones > 0 ? '+$value' : value;
}

Future<void> showPlaybackSettingsSheet(
  BuildContext context,
  AudioPlaybackService player,
) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => _PlaybackSettingsSheet(player: player),
  );
}

class PlaybackAdjustmentsIndicator extends StatelessWidget {
  final AudioPlaybackService player;

  const PlaybackAdjustmentsIndicator({super.key, required this.player});

  @override
  Widget build(BuildContext context) {
    final speedChanged = player.musicSpeed != 1.0;
    final pitchChanged = player.musicPitchSemitones != 0;
    if (!speedChanged && !pitchChanged) return const SizedBox.shrink();

    final color = Theme.of(context).colorScheme.primary;
    final textStyle = TextStyle(
      color: color,
      fontSize: 12,
      fontWeight: FontWeight.w700,
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (speedChanged) ...[
          Icon(Icons.speed, size: 15, color: color),
          const SizedBox(width: 3),
          Text('${player.musicSpeed.toStringAsFixed(1)}×', style: textStyle),
        ],
        if (speedChanged && pitchChanged) const SizedBox(width: 9),
        if (pitchChanged) ...[
          Icon(Icons.music_note, size: 15, color: color),
          const SizedBox(width: 2),
          Text(_pitchToneNumber(player.musicPitchSemitones), style: textStyle),
        ],
      ],
    );
  }
}

class _PlaybackSettingsSheet extends StatelessWidget {
  final AudioPlaybackService player;

  const _PlaybackSettingsSheet({required this.player});

  String _label(String uk, String ru, String en) =>
      switch (AppLanguage.instance.code) {
        'uk' => uk,
        'ru' => ru,
        _ => en,
      };

  String _speedLabel(double value) => '${value.toStringAsFixed(1)}×';

  String _pitchLabel(int semitones) {
    final number = _pitchToneNumber(semitones);
    final absoluteSemitones = semitones.abs();
    if (semitones == 0) {
      return _label('0 тонів', '0 тонов', '0 tones');
    }
    return switch (AppLanguage.instance.code) {
      'uk' => absoluteSemitones == 2 ? '$number тон' : '$number тона',
      'ru' => absoluteSemitones == 2 ? '$number тон' : '$number тона',
      _ => absoluteSemitones == 2 ? '$number tone' : '$number tones',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final systemBottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) => Padding(
        padding: EdgeInsets.fromLTRB(22, 0, 22, systemBottomInset + 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _label(
                'Налаштування відтворення',
                'Настройки воспроизведения',
                'Playback settings',
              ),
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 22),
            _SettingHeader(
              icon: Icons.speed,
              title: _label('Швидкість', 'Скорость', 'Speed'),
              value: _speedLabel(player.musicSpeed),
              resetLabel: _label('Скинути', 'Сбросить', 'Reset'),
              onReset: player.musicSpeed == 1.0 ? null : player.resetMusicSpeed,
            ),
            Slider(
              min: 0.5,
              max: 2.0,
              divisions: 15,
              value: player.musicSpeed,
              label: _speedLabel(player.musicSpeed),
              onChanged: player.setMusicSpeed,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '0.5×',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                  Text(
                    '1.0×',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                  Text(
                    '2.0×',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (player.supportsMusicPitchAdjustment) ...[
              const SizedBox(height: 22),
              _SettingHeader(
                icon: Icons.music_note,
                title: _label('Тональність', 'Тональность', 'Pitch'),
                value: _pitchLabel(player.musicPitchSemitones),
                resetLabel: _label('Скинути', 'Сбросить', 'Reset'),
                onReset: player.musicPitchSemitones == 0
                    ? null
                    : player.resetMusicPitch,
              ),
              Slider(
                min: -12,
                max: 12,
                divisions: 24,
                value: player.musicPitchSemitones.toDouble(),
                label: _pitchToneNumber(player.musicPitchSemitones),
                onChanged: (value) =>
                    player.setMusicPitchSemitones(value.round()),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '−6',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    Text('0', style: TextStyle(color: colors.onSurfaceVariant)),
                    Text(
                      '+6',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SettingHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String resetLabel;
  final VoidCallback? onReset;

  const _SettingHeader({
    required this.icon,
    required this.title,
    required this.value,
    required this.resetLabel,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, color: colors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(value, style: TextStyle(color: colors.onSurfaceVariant)),
            ],
          ),
        ),
        TextButton(onPressed: onReset, child: Text(resetLabel)),
      ],
    );
  }
}
