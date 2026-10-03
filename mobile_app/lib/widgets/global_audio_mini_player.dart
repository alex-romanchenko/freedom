import 'package:flutter/material.dart';

import '../screens/music_library_screen.dart';
import '../services/audio_playback_service.dart';
import '../services/main_tab_navigation_service.dart';
import 'music_player_sheet.dart';

class GlobalAudioMiniPlayer extends StatelessWidget {
  static const _musicBlue = Color(0xff257bf5);
  final ValueChanged<MusicTrack>? onShowInChat;
  final ValueChanged<int>? onDeleted;

  const GlobalAudioMiniPlayer({super.key, this.onShowInChat, this.onDeleted});

  String _format(Duration value) =>
      '${value.inMinutes}:${value.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  String _speedLabel(double value) =>
      value == value.roundToDouble() ? 'x${value.toInt()}' : 'x$value';

  @override
  Widget build(BuildContext context) {
    final service = AudioPlaybackService.instance;
    final colors = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        if (!service.visible || service.audioUrl == null) {
          return const SizedBox.shrink();
        }

        final total = service.duration.inMilliseconds > 0
            ? service.duration.inMilliseconds.toDouble()
            : 1.0;
        final current = service.position.inMilliseconds
            .clamp(0, total.toInt())
            .toDouble();
        final isChatMusic =
            service.isMusic &&
            service.activeMusicSource == MusicQueueSource.chat;

        return Material(
          color: Colors.transparent,
          child: Container(
            height: service.isMusic ? 46 : 58,
            margin: const EdgeInsets.fromLTRB(8, 6, 8, 4),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: Theme.of(context).brightness == Brightness.dark
                        ? 0.32
                        : 0.14,
                  ),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: service.isPlaying ? 'Pause' : 'Play',
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(
                    backgroundColor: _musicBlue,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    if (service.isMusic) {
                      final track = service
                          .playlistFor(service.activeMusicSource)
                          .where((item) => item.url == service.audioUrl)
                          .firstOrNull;
                      if (track != null) {
                        await service.toggleTrack(
                          track,
                          source: service.activeMusicSource,
                        );
                        return;
                      }
                    }
                    await service.toggle(
                      url: service.audioUrl!,
                      label:
                          service.title ??
                          (service.isMusic ? 'Music' : 'Voice message'),
                      fallbackSeconds: service.fallbackDuration,
                      music: service.isMusic,
                    );
                  },
                  icon: Icon(
                    service.isPlaying ? Icons.pause : Icons.play_arrow,
                  ),
                ),
                Expanded(
                  child: service.isMusic
                      ? InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            if (isChatMusic) {
                              showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: colors.surface,
                                builder: (_) => MusicPlayerSheet(
                                  onShowInChat: onShowInChat,
                                  onDeleted: onDeleted,
                                ),
                              );
                              return;
                            }
                            showMusicLibraryPlayer(context, initialSize: .78);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 5,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  service.title ?? 'Music',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                LinearProgressIndicator(
                                  value: total <= 1 ? 0 : current / total,
                                  minHeight: 2,
                                  color: _musicBlue,
                                  backgroundColor: _musicBlue.withValues(
                                    alpha: 0.18,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap:
                              service.conversationId == null ||
                                  service.messageId == null ||
                                  service.messageCreatedAt == null
                              ? null
                              : () => MainTabNavigationService.openMessage(
                                  conversationId: service.conversationId!,
                                  messageId: service.messageId!,
                                  createdAt: service.messageCreatedAt!,
                                ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  service.title ?? 'Voice message',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                LinearProgressIndicator(
                                  value: total <= 1 ? 0 : current / total,
                                  minHeight: 2,
                                  color: _musicBlue,
                                  backgroundColor: _musicBlue.withValues(
                                    alpha: 0.18,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${_format(service.position)} / ${_format(service.duration)}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.onSurface.withValues(
                                      alpha: 0.62,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
                if (!service.isMusic)
                  TextButton(
                    onPressed: service.cycleSpeed,
                    style: TextButton.styleFrom(
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.all(6),
                      foregroundColor: _musicBlue,
                    ),
                    child: Text(
                      _speedLabel(service.speed),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                IconButton(
                  tooltip: 'Close',
                  visualDensity: VisualDensity.compact,
                  onPressed: service.close,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
