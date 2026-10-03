import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';
import '../models/conversation_model.dart';
import '../services/audio_playback_service.dart';
import '../services/chat_service.dart';
import '../services/native_file_actions.dart';
import 'playlist_mode_button.dart';
import 'playback_settings_sheet.dart';

class MusicPlayerSheet extends StatefulWidget {
  final ValueChanged<MusicTrack>? onShowInChat;
  final ValueChanged<int>? onDeleted;

  const MusicPlayerSheet({super.key, this.onShowInChat, this.onDeleted});

  @override
  State<MusicPlayerSheet> createState() => _MusicPlayerSheetState();
}

class _MusicPlayerSheetState extends State<MusicPlayerSheet> {
  static const _musicBlue = Color(0xff257bf5);
  final player = AudioPlaybackService.instance;
  final chat = ChatService();

  String label(String uk, String ru, String en) =>
      switch (AppLanguage.instance.code) {
        'uk' => uk,
        'ru' => ru,
        _ => en,
      };

  String _formatDuration(Duration value) =>
      '${value.inMinutes}:${value.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  Future<void> _forward(MusicTrack track) async {
    final conversations = await chat.getConversations();
    if (!mounted) return;
    final target = await showModalBottomSheet<ConversationModel>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: conversations
              .where((item) => item.id != track.conversationId)
              .map(
                (item) => ListTile(
                  leading: const Icon(Icons.chat_bubble_outline),
                  title: Text(item.displayName ?? item.username ?? 'Chat'),
                  onTap: () => Navigator.pop(context, item),
                ),
              )
              .toList(),
        ),
      ),
    );
    if (target == null) {
      return;
    }
    await chat.forwardMessageId(
      conversation: target,
      messageId: track.messageId,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            label('Музику переслано', 'Музыка переслана', 'Music forwarded'),
          ),
        ),
      );
    }
  }

  Future<void> _delete(MusicTrack track) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
        final colors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xff171717) : Colors.white,
          surfaceTintColor: isDark ? const Color(0xff171717) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Text(
            label('Видалити', 'Удалить', 'Delete'),
            style: TextStyle(
              color: colors.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurface.withValues(alpha: 0.68),
              ),
              child: Text(label('Скасувати', 'Отмена', 'Cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: isDark
                    ? const Color(0xff2a1719)
                    : const Color(0xfffff1f2),
                foregroundColor: Colors.red,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(label('Видалити', 'Удалить', 'Delete')),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await chat.deleteMessage(track.messageId);
    final next = player
        .playlistFor(MusicQueueSource.chat)
        .where((item) => item.messageId != track.messageId)
        .toList();
    player.setPlaylist(next, source: MusicQueueSource.chat);
    if (player.activeMusicSource == MusicQueueSource.chat &&
        player.audioUrl == track.url) {
      await player.close();
    }
    widget.onDeleted?.call(track.messageId);
  }

  Future<void> _handleOption(String? selected, MusicTrack track) async {
    if (selected == 'forward') await _forward(track);
    if (selected == 'share') {
      await NativeFileActions.shareText(track.url);
    }
    if (selected == 'chat') {
      if (!mounted) return;
      Navigator.pop(context);
      widget.onShowInChat?.call(track);
    }
    if (selected == 'delete') await _delete(track);
    if (selected == 'playback_settings' && mounted) {
      await showPlaybackSettingsSheet(context, player);
    }
  }

  Widget _optionsButton(
    MusicTrack track, {
    bool includePlaybackSettings = false,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final menuColor = theme.brightness == Brightness.dark
        ? const Color(0xff242424)
        : Colors.white;
    final foreground = colors.onSurface;
    return PopupMenuButton<String>(
      color: menuColor,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      icon: Icon(Icons.more_vert, color: foreground),
      onSelected: (selected) => _handleOption(selected, track),
      itemBuilder: (_) => [
        if (includePlaybackSettings)
          PopupMenuItem(
            value: 'playback_settings',
            child: Row(
              children: [
                Icon(Icons.tune, color: foreground),
                const SizedBox(width: 12),
                Text(
                  label(
                    'Налаштування відтворення',
                    'Настройки воспроизведения',
                    'Playback settings',
                  ),
                  style: TextStyle(color: foreground),
                ),
              ],
            ),
          ),
        PopupMenuItem(
          value: 'forward',
          child: Row(
            children: [
              Icon(Icons.send_outlined, color: foreground),
              const SizedBox(width: 12),
              Text(
                label('Переслати', 'Переслать', 'Forward'),
                style: TextStyle(color: foreground),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'share',
          child: Row(
            children: [
              Icon(Icons.share_outlined, color: foreground),
              const SizedBox(width: 12),
              Text(
                label('Поділитися', 'Поделиться', 'Share'),
                style: TextStyle(color: foreground),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'chat',
          child: Row(
            children: [
              Icon(Icons.visibility_outlined, color: foreground),
              const SizedBox(width: 12),
              Text(
                label('Показати в чаті', 'Показать в чате', 'Show in chat'),
                style: TextStyle(color: foreground),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              const Icon(Icons.delete_outline, color: Colors.red),
              const SizedBox(width: 12),
              Text(
                label('Видалити', 'Удалить', 'Delete'),
                style: const TextStyle(color: Colors.red),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _playbackModeButton() =>
      PlaylistModeButton(player: player, activeColor: _musicBlue);

  void _reorderTracks(int oldIndex, int newIndex) {
    final tracks = [...player.playlistFor(MusicQueueSource.chat)];
    if (oldIndex < 0 || oldIndex >= tracks.length) return;
    if (newIndex < 0 || newIndex >= tracks.length || oldIndex == newIndex) {
      return;
    }
    final track = tracks.removeAt(oldIndex);
    tracks.insert(newIndex, track);
    player.setPlaylist(tracks, source: MusicQueueSource.chat);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final tracks = player.playlistFor(MusicQueueSource.chat);
      final colors = Theme.of(context).colorScheme;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final current = player.activeMusicSource == MusicQueueSource.chat
          ? tracks.where((item) => item.url == player.audioUrl).firstOrNull
          : null;
      return SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .78,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade400,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ReorderableListView.builder(
                  itemCount: tracks.length,
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 14),
                  onReorderItem: _reorderTracks,
                  proxyDecorator: (child, index, animation) => AnimatedBuilder(
                    animation: animation,
                    builder: (context, _) => Transform.scale(
                      scale: 1 + animation.value * .02,
                      child: child,
                    ),
                  ),
                  itemBuilder: (_, index) {
                    final track = tracks[index];
                    final active =
                        player.activeMusicSource == MusicQueueSource.chat &&
                        track.url == player.audioUrl;
                    final trackDuration = Duration(
                      seconds: active && player.duration.inSeconds > 0
                          ? player.duration.inSeconds
                          : player.durationForTrack(track),
                    );
                    return AnimatedContainer(
                      key: ValueKey('${track.messageId}:${track.url}'),
                      duration: const Duration(milliseconds: 220),
                      margin: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: active
                            ? Border.all(
                                color: _musicBlue.withValues(alpha: .28),
                              )
                            : isDark
                            ? Border.all(
                                color: colors.onSurface.withValues(alpha: .11),
                                width: .65,
                              )
                            : null,
                        boxShadow: [
                          BoxShadow(
                            color: active
                                ? _musicBlue.withValues(
                                    alpha: isDark ? .30 : .22,
                                  )
                                : Colors.black.withValues(
                                    alpha: isDark ? .42 : .11,
                                  ),
                            blurRadius: active ? 15 : 9,
                            spreadRadius: active ? 1 : 0,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Material(
                        color: active
                            ? Color.alphaBlend(
                                _musicBlue.withValues(
                                  alpha: isDark ? .18 : .08,
                                ),
                                colors.surface,
                              )
                            : (isDark
                                  ? colors.surfaceContainerHigh
                                  : colors.surface),
                        borderRadius: BorderRadius.circular(16),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: _musicBlue,
                            foregroundColor: Colors.white,
                            child: Icon(
                              active && player.isPlaying
                                  ? Icons.pause
                                  : Icons.play_arrow,
                            ),
                          ),
                          title: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: active
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            active
                                ? '${_formatDuration(player.position)} / ${_formatDuration(trackDuration)}'
                                : _formatDuration(trackDuration),
                          ),
                          onTap: () => player.toggleTrack(
                            track,
                            source: MusicQueueSource.chat,
                          ),
                          trailing: _optionsButton(track),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (current != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(22, 14, 12, 14),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: isDark
                        ? Border.all(
                            color: colors.onSurface.withValues(alpha: .11),
                            width: .65,
                          )
                        : null,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? .55 : .16,
                        ),
                        blurRadius: 16,
                        spreadRadius: 1,
                        offset: const Offset(0, -5),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        current.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Slider(
                        activeColor: _musicBlue,
                        inactiveColor: _musicBlue.withValues(alpha: 0.18),
                        value: player.position.inMilliseconds
                            .clamp(
                              0,
                              player.duration.inMilliseconds > 0
                                  ? player.duration.inMilliseconds
                                  : 1,
                            )
                            .toDouble(),
                        max:
                            (player.duration.inMilliseconds > 0
                                    ? player.duration.inMilliseconds
                                    : 1)
                                .toDouble(),
                        onChanged: (value) =>
                            player.seek(Duration(milliseconds: value.toInt())),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Row(
                          children: [
                            Text(_formatDuration(player.position)),
                            const Spacer(),
                            PlaybackAdjustmentsIndicator(player: player),
                            if (player.musicSpeed != 1.0 ||
                                player.musicPitchSemitones != 0)
                              const SizedBox(width: 12),
                            Text(_formatDuration(player.duration)),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _playbackModeButton(),
                          GestureDetector(
                            onTap: player.playPrevious,
                            onLongPressStart: (_) => player.startRewind(),
                            onLongPressEnd: (_) => player.stopRewind(),
                            onLongPressCancel: player.stopRewind,
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(Icons.skip_previous),
                            ),
                          ),
                          IconButton(
                            onPressed: () => player.toggleTrack(
                              current,
                              source: MusicQueueSource.chat,
                            ),
                            style: IconButton.styleFrom(
                              backgroundColor: _musicBlue,
                              foregroundColor: Colors.white,
                            ),
                            icon: Icon(
                              player.isPlaying ? Icons.pause : Icons.play_arrow,
                            ),
                            iconSize: 34,
                          ),
                          GestureDetector(
                            onTap: player.playNext,
                            onLongPressStart: (_) => player.startFastForward(),
                            onLongPressEnd: (_) => player.stopFastForward(),
                            onLongPressCancel: player.stopFastForward,
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(Icons.skip_next),
                            ),
                          ),
                          _optionsButton(
                            current,
                            includePlaybackSettings: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
