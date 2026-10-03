import 'package:flutter/material.dart';

import '../services/audio_playback_service.dart';

class AudioMessagePlayer extends StatelessWidget {
  final String audioUrl;
  final int duration;
  final bool isMine;
  final DateTime createdAt;
  final String status;
  final String? title;
  final String? artist;
  final bool isMusic;
  final Future<void> Function()? onPrepareMusic;
  final int? messageId;
  final int? conversationId;
  final String? senderName;
  final String? senderAvatarUrl;

  const AudioMessagePlayer({
    super.key,
    required this.audioUrl,
    required this.duration,
    required this.isMine,
    required this.createdAt,
    required this.status,
    this.title,
    this.artist,
    this.isMusic = false,
    this.onPrepareMusic,
    this.messageId,
    this.conversationId,
    this.senderName,
    this.senderAvatarUrl,
  });

  String format(Duration value) {
    final min = value.inMinutes;
    final sec = value.inSeconds % 60;
    return '$min:${sec.toString().padLeft(2, '0')}';
  }

  String get playbackSpeedLabel {
    final speed = AudioPlaybackService.instance.speed;
    return speed == speed.roundToDouble() ? 'x${speed.toInt()}' : 'x$speed';
  }

  Widget buildMessageMeta(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final time =
        '${createdAt.hour.toString().padLeft(2, '0')}:${createdAt.minute.toString().padLeft(2, '0')}';
    final statusIcon = status == 'read' || status == 'delivered'
        ? Icons.done_all
        : Icons.check;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          time,
          style: TextStyle(
            color: isDark ? Colors.white70 : Colors.black54,
            fontSize: 11,
          ),
        ),
        if (isMine) ...[
          const SizedBox(width: 3),
          Icon(
            statusIcon,
            size: 14,
            color: status == 'read'
                ? const Color(0xff38bdf8)
                : isDark
                ? Colors.white70
                : Colors.black54,
          ),
        ],
      ],
    );
  }

  bool get hasTrackInfo =>
      (title != null && title!.trim().isNotEmpty) ||
      (artist != null && artist!.trim().isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final service = AudioPlaybackService.instance;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = Theme.of(context).colorScheme.onSurface;
    final activeTrackColor = isDark
        ? const Color(0xff60a5fa)
        : const Color(0xff2563eb);
    final inactiveTrackColor = isDark
        ? Colors.white.withValues(alpha: 0.28)
        : Colors.black.withValues(alpha: 0.18);
    final trackTitle = title?.trim() ?? '';
    final trackArtist = artist?.trim() ?? '';

    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final isCurrent = service.audioUrl == audioUrl;
        final totalDuration = isCurrent
            ? service.duration
            : Duration(
                seconds: duration > 0
                    ? duration
                    : service.durationForUrl(audioUrl),
              );
        final position = isCurrent ? service.position : Duration.zero;
        final max = totalDuration.inMilliseconds > 0
            ? totalDuration.inMilliseconds.toDouble()
            : 1.0;
        final value = position.inMilliseconds.clamp(0, max.toInt()).toDouble();

        return SizedBox(
          width: double.infinity,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasTrackInfo) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 4, right: 22, top: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (trackTitle.isNotEmpty)
                        Text(
                          trackTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      if (trackArtist.isNotEmpty)
                        Text(
                          trackArtist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textColor.withValues(alpha: 0.68),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
              ],
              SizedBox(
                height: 36,
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () async {
                        if (isMusic) {
                          await onPrepareMusic?.call();
                          final track = service
                              .playlistFor(MusicQueueSource.chat)
                              .where((item) => item.url == audioUrl)
                              .firstOrNull;
                          if (track != null) {
                            await service.toggleTrack(
                              track,
                              source: MusicQueueSource.chat,
                            );
                            return;
                          }
                        }
                        await service.toggle(
                          url: audioUrl,
                          label: isMusic ? (title ?? 'Music') : 'Audio message',
                          fallbackSeconds: duration,
                          music: isMusic,
                          sourceMessageId: messageId,
                          sourceConversationId: conversationId,
                          sourceCreatedAt: createdAt,
                          sourceName: senderName,
                          sourceAvatarUrl: senderAvatarUrl,
                        );
                      },
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 36,
                        height: 36,
                      ),
                      icon: Icon(
                        isCurrent && service.isPlaying
                            ? Icons.pause_circle
                            : Icons.play_circle,
                        color: textColor,
                        size: 30,
                      ),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: activeTrackColor,
                          inactiveTrackColor: inactiveTrackColor,
                          thumbColor: activeTrackColor,
                          overlayColor: activeTrackColor.withValues(
                            alpha: 0.16,
                          ),
                          trackHeight: 3,
                        ),
                        child: Slider(
                          min: 0,
                          max: max,
                          value: value,
                          onChanged: (next) async {
                            final nextPosition = Duration(
                              milliseconds: next.toInt(),
                            );
                            if (isCurrent) {
                              await service.seek(nextPosition);
                            } else {
                              if (isMusic) await onPrepareMusic?.call();
                              await service.seekTo(
                                url: audioUrl,
                                label: isMusic
                                    ? (title ?? 'Music')
                                    : 'Audio message',
                                fallbackSeconds: duration,
                                position: nextPosition,
                                music: isMusic,
                              );
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 24,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${format(position)} / ${format(totalDuration)}',
                        style: TextStyle(
                          color: textColor.withValues(alpha: 0.68),
                          fontSize: 11,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 30,
                      height: 30,
                      child: TextButton(
                        onPressed: service.cycleSpeed,
                        style: TextButton.styleFrom(
                          minimumSize: Size.zero,
                          padding: const EdgeInsets.all(2),
                          backgroundColor: const Color(0x1a2563eb),
                          foregroundColor: const Color(0xff2563eb),
                          shape: const CircleBorder(),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            playbackSpeedLabel,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: buildMessageMeta(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
