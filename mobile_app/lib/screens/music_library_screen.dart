import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../localization/app_localizations.dart';
import '../services/audio_playback_service.dart';
import '../services/local_playlist_service.dart';
import '../services/native_file_actions.dart';
import '../services/system_ui_service.dart';
import '../widgets/music_picker_sheet.dart' as picker;
import '../widgets/playback_settings_sheet.dart';
import '../widgets/playlist_mode_button.dart';

Future<void> showMusicLibraryPlayer(
  BuildContext context, {
  double initialSize = 1,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  SystemUiService.beginPlayerOverlay(isDark: isDark);
  try {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (_) => MusicLibraryScreen(initialSize: initialSize),
    );
  } finally {
    SystemUiService.endPlayerOverlay(isDark: isDark);
  }
}

class MusicLibraryScreen extends StatefulWidget {
  final double initialSize;

  const MusicLibraryScreen({super.key, this.initialSize = 1});

  @override
  State<MusicLibraryScreen> createState() => _MusicLibraryScreenState();
}

class _MusicLibraryScreenState extends State<MusicLibraryScreen>
    with WidgetsBindingObserver {
  static const _blue = Color(0xff257bf5);
  final _player = AudioPlaybackService.instance;
  final _storage = LocalPlaylistService();
  final _sheetController = DraggableScrollableController();
  final _tabsScrollController = ScrollController();

  List<LocalPlaylist> _playlists = const [];
  int _selectedIndex = 0;
  late double _sheetSize;

  String _label(String uk, String ru, String en) =>
      switch (AppLanguage.instance.code) {
        'uk' => uk,
        'ru' => ru,
        _ => en,
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sheetSize = widget.initialSize;
    _sheetController.addListener(_onSheetChanged);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sheetController.removeListener(_onSheetChanged);
    _sheetController.dispose();
    _tabsScrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _restorePlayerSystemUi();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restorePlayerSystemUi();
    });
    Future<void>.delayed(
      const Duration(milliseconds: 250),
      _restorePlayerSystemUi,
    );
  }

  void _restorePlayerSystemUi() {
    if (!mounted) return;
    SystemUiService.applyPlayer(
      isDark: Theme.of(context).brightness == Brightness.dark,
    );
  }

  void _onSheetChanged() {
    if (!mounted) return;
    final size = _sheetController.size;
    if ((size - _sheetSize).abs() > .01) setState(() => _sheetSize = size);
  }

  Future<void> _load() async {
    var playlists = await _storage.load();
    if (playlists.isEmpty) {
      playlists = [
        LocalPlaylist(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          name: _label('Список 1', 'Список 1', 'List 1'),
        ),
      ];
      await _storage.save(playlists);
    }
    if (!mounted) return;
    var selectedIndex = 0;
    final currentUrl =
        _player.activeMusicSource == MusicQueueSource.localLibrary
        ? _player.audioUrl
        : null;
    if (currentUrl != null) {
      final matchingIndex = playlists.indexWhere(
        (playlist) => playlist.tracks.any((track) => track.url == currentUrl),
      );
      if (matchingIndex >= 0) selectedIndex = matchingIndex;
    }
    setState(() {
      _playlists = playlists;
      _selectedIndex = selectedIndex;
    });
    if (currentUrl == null ||
        playlists[selectedIndex].tracks.any(
          (track) => track.url == currentUrl,
        )) {
      _player.setPlaylist(
        playlists[selectedIndex].tracks,
        source: MusicQueueSource.localLibrary,
      );
    }
  }

  LocalPlaylist? get _selected => _playlists.isEmpty
      ? null
      : _playlists[_selectedIndex.clamp(0, _playlists.length - 1)];

  Future<void> _save(List<LocalPlaylist> playlists) async {
    setState(() => _playlists = playlists);
    await _storage.save(playlists);
  }

  Future<void> _addPlaylist() async {
    final number = _playlists.length + 1;
    final playlist = LocalPlaylist(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: _label('Список $number', 'Список $number', 'List $number'),
    );
    await _save([..._playlists, playlist]);
    if (!mounted) return;
    setState(() => _selectedIndex = _playlists.length - 1);
    _player.setPlaylist(playlist.tracks, source: MusicQueueSource.localLibrary);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_tabsScrollController.hasClients) return;
      _tabsScrollController.animateTo(
        _tabsScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _renamePlaylist(int index) async {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    var editedName = _playlists[index].name;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isDark ? const Color(0xff171717) : Colors.white,
        surfaceTintColor: isDark ? const Color(0xff171717) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          _label('Назва списку', 'Название списка', 'Playlist name'),
          style: TextStyle(
            color: colors.onSurface,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: TextFormField(
          initialValue: editedName,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (value) => editedName = value,
          onFieldSubmitted: (value) =>
              Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            style: TextButton.styleFrom(
              foregroundColor: colors.onSurface.withValues(alpha: .68),
            ),
            child: Text(_label('Скасувати', 'Отмена', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, editedName.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark
                  ? const Color(0xff17243a)
                  : const Color(0xffeaf3ff),
              foregroundColor: _blue,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            child: Text(_label('Зберегти', 'Сохранить', 'Save')),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final next = [..._playlists];
    next[index] = next[index].copyWith(name: name);
    await _save(next);
  }

  Future<void> _deletePlaylist(int index) async {
    final playlist = _playlists[index];
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isDark ? const Color(0xff171717) : Colors.white,
        surfaceTintColor: isDark ? const Color(0xff171717) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          _label('Видалити список?', 'Удалить список?', 'Delete playlist?'),
          style: TextStyle(
            color: colors.onSurface,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          _label(
            'Список «${playlist.name}» і всі додані до нього треки буде видалено.',
            'Список «${playlist.name}» и все добавленные в него треки будут удалены.',
            '“${playlist.name}” and all tracks added to it will be removed.',
          ),
          style: TextStyle(color: colors.onSurface.withValues(alpha: .78)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: colors.onSurface.withValues(alpha: .68),
            ),
            child: Text(_label('Скасувати', 'Отмена', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark
                  ? const Color(0xff2a1719)
                  : const Color(0xfffff1f2),
              foregroundColor: const Color(0xffdc2626),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            child: Text(_label('Видалити', 'Удалить', 'Delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final removedCurrentTrack =
        _player.activeMusicSource == MusicQueueSource.localLibrary &&
        playlist.tracks.any((track) => track.url == _player.audioUrl);
    final next = [..._playlists]..removeAt(index);
    final nextIndex = next.isEmpty ? 0 : index.clamp(0, next.length - 1);
    setState(() => _selectedIndex = nextIndex);
    if (removedCurrentTrack) await _player.close();
    await _save(next);
    _player.setPlaylist(
      next.isEmpty ? const [] : next[nextIndex].tracks,
      source: MusicQueueSource.localLibrary,
    );
  }

  void _selectPlaylist(int index) {
    setState(() => _selectedIndex = index);
    _player.setPlaylist(
      _playlists[index].tracks,
      source: MusicQueueSource.localLibrary,
    );
  }

  Future<void> _pickTracks() async {
    final selected = await showModalBottomSheet<List<picker.MusicPickerResult>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const picker.MusicPickerSheet(allowMultiple: true),
    );
    final playlist = _selected;
    if (selected == null || selected.isEmpty || playlist == null || !mounted) {
      return;
    }

    final existing = playlist.tracks.map((track) => track.url).toSet();
    final now = DateTime.now();
    final additions = selected
        .map((track) {
          final url =
              track.uri ??
              Uri.file(track.path, windows: Platform.isWindows).toString();
          return MusicTrack(
            messageId: track.id ?? url.hashCode,
            conversationId: 0,
            url: url,
            title: track.title?.trim().isNotEmpty == true
                ? track.title!.trim()
                : track.name,
            duration: track.durationSeconds,
            createdAt: now,
            senderName: track.artist,
          );
        })
        .where((track) => !existing.contains(track.url))
        .toList();
    if (additions.isEmpty) return;
    final next = [..._playlists];
    next[_selectedIndex] = playlist.copyWith(
      tracks: [...playlist.tracks, ...additions],
    );
    await _save(next);
    _player.setPlaylist(
      next[_selectedIndex].tracks,
      source: MusicQueueSource.localLibrary,
    );
  }

  Future<void> _removeTrack(MusicTrack track) async {
    final playlist = _selected;
    if (playlist == null) return;
    final next = [..._playlists];
    next[_selectedIndex] = playlist.copyWith(
      tracks: playlist.tracks.where((item) => item.url != track.url).toList(),
    );
    if (_player.activeMusicSource == MusicQueueSource.localLibrary &&
        _player.audioUrl == track.url) {
      await _player.close();
    }
    await _save(next);
    _player.setPlaylist(
      next[_selectedIndex].tracks,
      source: MusicQueueSource.localLibrary,
    );
  }

  Future<void> _shareTrack(MusicTrack track) async {
    final shared = await NativeFileActions.shareFile(
      track.url,
      name: track.title,
      mimeType: 'audio/*',
    );
    if (!shared && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _label(
              'Не вдалося поділитися треком',
              'Не удалось поделиться треком',
              'Could not share the track',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _reorderTracks(int oldIndex, int newIndex) async {
    final playlist = _selected;
    if (playlist == null || oldIndex == newIndex) return;
    if (oldIndex < 0 || oldIndex >= playlist.tracks.length) return;
    if (_sheetSize < .9 &&
        _player.activeMusicSource == MusicQueueSource.localLibrary &&
        _player.audioUrl != null) {
      final visibleQueue = _player.playlistFor(MusicQueueSource.localLibrary);
      final isSelectedPlaylist =
          visibleQueue.length == playlist.tracks.length &&
          List.generate(
            visibleQueue.length,
            (index) => visibleQueue[index].url == playlist.tracks[index].url,
          ).every((matches) => matches);
      if (!isSelectedPlaylist) return;
    }
    if (newIndex < 0 || newIndex >= playlist.tracks.length) return;

    final reordered = [...playlist.tracks];
    final track = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, track);

    final next = [..._playlists];
    next[_selectedIndex] = playlist.copyWith(tracks: reordered);
    await _save(next);
    _player.setPlaylist(reordered, source: MusicQueueSource.localLibrary);
  }

  Future<void> _playFirstTrack() async {
    final tracks = _selected?.tracks ?? const <MusicTrack>[];
    if (tracks.isEmpty) return;
    _player.setPlaylist(tracks, source: MusicQueueSource.localLibrary);
    await _player.playTrack(
      tracks.first,
      source: MusicQueueSource.localLibrary,
    );
  }

  bool _localQueueOwnsCurrent(List<MusicTrack> tracks) =>
      _player.activeMusicSource == MusicQueueSource.localLibrary &&
      _player.audioUrl != null &&
      tracks.any((track) => track.url == _player.audioUrl);

  Future<void> _playNextFromLocalQueue() async {
    final tracks = _selected?.tracks ?? const <MusicTrack>[];
    if (tracks.isEmpty) return;
    if (!_localQueueOwnsCurrent(tracks)) {
      await _playFirstTrack();
      return;
    }
    await _player.playNext();
  }

  Future<void> _playPreviousFromLocalQueue() async {
    final tracks = _selected?.tracks ?? const <MusicTrack>[];
    if (tracks.isEmpty) return;
    if (!_localQueueOwnsCurrent(tracks)) {
      await _playFirstTrack();
      return;
    }
    await _player.playPrevious();
  }

  String _duration(Duration value) =>
      '${value.inMinutes}:${value.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  void _dragHandle(DragUpdateDetails details) {
    if (!_sheetController.isAttached) return;
    final height = MediaQuery.sizeOf(context).height;
    _sheetController.jumpTo(
      (_sheetController.size - details.delta.dy / height).clamp(.12, 1.0),
    );
  }

  Future<void> _finishHandleDrag(DragEndDetails details) async {
    if (!_sheetController.isAttached) return;
    final velocity = details.primaryVelocity ?? 0;
    final current = _sheetController.size;
    final target = velocity < -250
        ? (current < .78 ? .78 : 1.0)
        : velocity > 250
        ? (current > .78 ? .78 : .12)
        : [
            0.12,
            0.78,
            1.0,
          ].reduce((a, b) => (a - current).abs() < (b - current).abs() ? a : b);
    await _sheetController.animateTo(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _tabs(ColorScheme colors) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tabWidth = (MediaQuery.sizeOf(context).width * .25).clamp(
      84.0,
      124.0,
    );
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      child: _sheetSize < .9
          ? const SizedBox.shrink()
          : SizedBox(
              height: 62,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const plusExtent = 63.0;
                  final tabsExtent = 14 + _playlists.length * (tabWidth + 6);
                  final maxTabsExtent = (constraints.maxWidth - plusExtent)
                      .clamp(0.0, double.infinity);
                  final tabsViewport = tabsExtent.clamp(0.0, maxTabsExtent);
                  return Row(
                    children: [
                      SizedBox(
                        width: tabsViewport,
                        child: ListView.builder(
                          controller: _tabsScrollController,
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
                          itemCount: _playlists.length,
                          itemBuilder: (context, index) {
                            final selected = index == _selectedIndex;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: tabWidth,
                              margin: const EdgeInsets.fromLTRB(3, 3, 3, 3),
                              decoration: BoxDecoration(
                                color: selected
                                    ? (isDark ? colors.surface : Colors.white)
                                    : colors.surfaceContainerHighest.withValues(
                                        alpha: isDark ? .72 : .58,
                                      ),
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(14),
                                  bottom: Radius.circular(8),
                                ),
                                border: Border.all(
                                  color: selected
                                      ? _blue.withValues(alpha: .42)
                                      : colors.outlineVariant.withValues(
                                          alpha: .38,
                                        ),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: selected
                                        ? (isDark
                                              ? _blue.withValues(alpha: .30)
                                              : Colors.black.withValues(
                                                  alpha: .20,
                                                ))
                                        : Colors.black.withValues(
                                            alpha: isDark ? .38 : .10,
                                          ),
                                    blurRadius: selected ? 10 : 6,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(14),
                                  bottom: Radius.circular(8),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => _selectPlaylist(index),
                                  onLongPress: () => _renamePlaylist(index),
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      left: 9,
                                      right: 6,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _playlists[index].name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: selected
                                                  ? _blue
                                                  : colors.onSurfaceVariant,
                                              fontWeight: selected
                                                  ? FontWeight.w800
                                                  : FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        Tooltip(
                                          message: _label(
                                            'Видалити список',
                                            'Удалить список',
                                            'Delete playlist',
                                          ),
                                          child: InkWell(
                                            customBorder: const CircleBorder(),
                                            onTap: () => _deletePlaylist(index),
                                            child: Container(
                                              width: 19,
                                              height: 19,
                                              decoration: BoxDecoration(
                                                color: colors.onSurface
                                                    .withValues(
                                                      alpha: isDark ? .18 : .10,
                                                    ),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                Icons.close,
                                                size: 13,
                                                color: colors.onSurface
                                                    .withValues(alpha: .72),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(5, 9, 10, 13),
                        child: Material(
                          color: colors.surfaceContainerHighest.withValues(
                            alpha: isDark ? .72 : .62,
                          ),
                          borderRadius: BorderRadius.circular(13),
                          child: IconButton(
                            tooltip: _label(
                              'Новий список',
                              'Новый список',
                              'New playlist',
                            ),
                            onPressed: _addPlaylist,
                            icon: const Icon(Icons.add, color: _blue),
                          ),
                        ),
                      ),
                      const Spacer(),
                    ],
                  );
                },
              ),
            ),
    );
  }

  Widget _trackList(ScrollController controller, ColorScheme colors) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tracks = _selected?.tracks ?? const <MusicTrack>[];
    if (tracks.isEmpty) {
      return Expanded(
        child: ListView(
          controller: controller,
          children: [
            const SizedBox(height: 120),
            Icon(Icons.library_music_outlined, size: 58, color: colors.outline),
            const SizedBox(height: 12),
            Center(
              child: Text(
                _label(
                  'У цьому списку ще немає музики',
                  'В этом списке пока нет музыки',
                  'No music in this playlist yet',
                ),
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
    }
    return Expanded(
      child: ReorderableListView.builder(
        scrollController: controller,
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        itemCount: tracks.length,
        onReorderItem: _reorderTracks,
        proxyDecorator: (child, index, animation) => AnimatedBuilder(
          animation: animation,
          builder: (context, _) =>
              Transform.scale(scale: 1 + animation.value * .02, child: child),
        ),
        itemBuilder: (context, index) {
          final track = tracks[index];
          final active =
              _player.activeMusicSource == MusicQueueSource.localLibrary &&
              _player.audioUrl == track.url;
          final total = active && _player.duration.inSeconds > 0
              ? _player.duration
              : Duration(seconds: track.duration);
          return AnimatedContainer(
            key: ValueKey('${track.messageId}:${track.url}'),
            duration: const Duration(milliseconds: 220),
            margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: active
                  ? Border.all(color: _blue.withValues(alpha: .28))
                  : isDark
                  ? Border.all(
                      color: colors.onSurface.withValues(alpha: .11),
                      width: .65,
                    )
                  : null,
              boxShadow: [
                BoxShadow(
                  color: active
                      ? _blue.withValues(alpha: isDark ? .30 : .22)
                      : Colors.black.withValues(alpha: isDark ? .42 : .11),
                  blurRadius: active ? 15 : 9,
                  spreadRadius: active ? 1 : 0,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Material(
              color: active
                  ? Color.alphaBlend(
                      _blue.withValues(alpha: isDark ? .18 : .08),
                      colors.surface,
                    )
                  : (isDark ? colors.surfaceContainerHigh : colors.surface),
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: _blue,
                  foregroundColor: Colors.white,
                  child: Icon(
                    active && _player.isPlaying
                        ? Icons.pause
                        : Icons.play_arrow,
                  ),
                ),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  active
                      ? '${_duration(_player.position)} / ${_duration(total)}'
                      : _duration(total),
                ),
                onTap: () => _player.toggleTrack(
                  track,
                  source: MusicQueueSource.localLibrary,
                ),
                trailing: PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert),
                  color: isDark ? const Color(0xff262626) : Colors.white,
                  surfaceTintColor: Colors.transparent,
                  shadowColor: Colors.black.withValues(
                    alpha: isDark ? .72 : .28,
                  ),
                  elevation: 14,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: isDark
                          ? const Color(0xff383838)
                          : const Color(0xffe5e7eb),
                    ),
                  ),
                  onSelected: (value) async {
                    if (value == 'share') await _shareTrack(track);
                    if (value == 'remove') _removeTrack(track);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'share',
                      child: Row(
                        children: [
                          Icon(Icons.share_outlined, color: colors.onSurface),
                          const SizedBox(width: 10),
                          Text(
                            _label('Поділитися', 'Поделиться', 'Share'),
                            style: TextStyle(
                              color: colors.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'remove',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.remove_circle_outline,
                            color: Color(0xffef4444),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            _label(
                              'Прибрати зі списку',
                              'Убрать из списка',
                              'Remove from playlist',
                            ),
                            style: TextStyle(
                              color: isDark
                                  ? const Color(0xffff7b7b)
                                  : const Color(0xffc62828),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _controls(ColorScheme colors, double bottomInset) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final localTracks = _selected?.tracks ?? const <MusicTrack>[];
    final ownsCurrent = _localQueueOwnsCurrent(localTracks);
    MusicTrack? current;
    if (_player.isMusic && _player.audioUrl != null) {
      final activeTracks = _player.playlistFor(_player.activeMusicSource);
      for (final track in activeTracks) {
        if (track.url == _player.audioUrl) current = track;
      }
      current ??= MusicTrack(
        messageId: _player.audioUrl.hashCode,
        conversationId: 0,
        url: _player.audioUrl!,
        title: _player.title ?? _label('Музика', 'Музыка', 'Music'),
        duration: _player.fallbackDuration,
        createdAt: DateTime.now(),
      );
    }
    return Container(
      padding: EdgeInsets.fromLTRB(22, 12, 12, 12 + bottomInset),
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
            color: Colors.black.withValues(alpha: isDark ? .55 : .16),
            blurRadius: 16,
            spreadRadius: 1,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (current != null)
            Text(
              current.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            )
          else
            const SizedBox(height: 20),
          Slider(
            activeColor: _blue,
            inactiveColor: _blue.withValues(alpha: .18),
            value: current == null
                ? 0
                : _player.position.inMilliseconds
                      .clamp(
                        0,
                        _player.duration.inMilliseconds > 0
                            ? _player.duration.inMilliseconds
                            : 1,
                      )
                      .toDouble(),
            max: current == null
                ? 1
                : (_player.duration.inMilliseconds > 0
                          ? _player.duration.inMilliseconds
                          : 1)
                      .toDouble(),
            onChanged: current == null
                ? (_) {}
                : (value) =>
                      _player.seek(Duration(milliseconds: value.toInt())),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                Text(current == null ? '0:00' : _duration(_player.position)),
                const Spacer(),
                if (current != null) ...[
                  PlaybackAdjustmentsIndicator(player: _player),
                  if (_player.musicSpeed != 1.0 ||
                      _player.musicPitchSemitones != 0)
                    const SizedBox(width: 12),
                ],
                Text(current == null ? '0:00' : _duration(_player.duration)),
              ],
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              PlaylistModeButton(
                player: _player,
                activeColor: _blue,
                enabled: ownsCurrent,
              ),
              IconButton(
                onPressed: localTracks.isEmpty
                    ? null
                    : _playPreviousFromLocalQueue,
                icon: const Icon(Icons.skip_previous),
              ),
              IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: _blue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(62, 62),
                ),
                onPressed: current == null
                    ? _playFirstTrack
                    : _player.toggleCurrentPlayback,
                iconSize: 34,
                icon: Icon(
                  current != null && _player.isPlaying
                      ? Icons.pause
                      : Icons.play_arrow,
                ),
              ),
              IconButton(
                onPressed: localTracks.isEmpty ? null : _playNextFromLocalQueue,
                icon: const Icon(Icons.skip_next),
              ),
              IconButton(
                tooltip: _label(
                  'Налаштування відтворення',
                  'Настройки воспроизведения',
                  'Playback settings',
                ),
                onPressed: current != null
                    ? () => showPlaybackSettingsSheet(context, _player)
                    : null,
                icon: const Icon(Icons.more_vert),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final view = View.of(context);
    final bottomInset = view.viewPadding.bottom / view.devicePixelRatio;
    final topInset = view.viewPadding.top / view.devicePixelRatio;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiService.styleForPlayer(isDark: isDark),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: ListenableBuilder(
          listenable: _player,
          builder: (context, _) => Stack(
            children: [
              DraggableScrollableSheet(
                controller: _sheetController,
                initialChildSize: widget.initialSize,
                minChildSize: .12,
                maxChildSize: 1,
                shouldCloseOnMinExtent: true,
                snap: true,
                snapSizes: const [.12, .78, 1],
                builder: (context, scrollController) => Material(
                  color: colors.surface,
                  elevation: 12,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      if (_sheetSize < .98)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragUpdate: _dragHandle,
                          onVerticalDragEnd: _finishHandleDrag,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 100,
                            ),
                            child: Container(
                              width: 60,
                              height: 5,
                              decoration: BoxDecoration(
                                color: colors.onSurface.withValues(alpha: .3),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                          ),
                        )
                      else
                        SizedBox(height: topInset + 8),
                      _tabs(colors),
                      if (_sheetSize > .2) ...[
                        _trackList(scrollController, colors),
                        if (_sheetSize > .48) _controls(colors, bottomInset),
                      ] else
                        Expanded(child: ListView(controller: scrollController)),
                    ],
                  ),
                ),
              ),
              if (_sheetSize > .45)
                Positioned(
                  right: 24,
                  bottom: _sheetSize > .48
                      ? 190 + bottomInset
                      : 26 + bottomInset,
                  child: FloatingActionButton(
                    heroTag: 'add-local-music',
                    onPressed: _pickTracks,
                    backgroundColor: _blue,
                    foregroundColor: Colors.white,
                    shape: const CircleBorder(),
                    child: const Icon(Icons.add, size: 32),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
