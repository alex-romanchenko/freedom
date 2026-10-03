import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:permission_handler/permission_handler.dart';

import '../localization/app_localizations.dart';

class MusicPickerResult {
  final String path;
  final String name;
  final int durationSeconds;
  final int? id;
  final String? title;
  final String? artist;
  final String? uri;

  const MusicPickerResult({
    required this.path,
    required this.name,
    required this.durationSeconds,
    this.id,
    this.title,
    this.artist,
    this.uri,
  });
}

class MusicTrack {
  final int id;
  final String title;
  final String artist;
  final int durationMs;
  final String path;
  final String name;
  final String? uri;

  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.durationMs,
    required this.path,
    required this.name,
    this.uri,
  });

  factory MusicTrack.fromMap(Map<dynamic, dynamic> map) {
    final title = (map['title'] as String?)?.trim();
    final name = (map['name'] as String?)?.trim();
    final artist = (map['artist'] as String?)?.trim();

    return MusicTrack(
      id: (map['id'] as num?)?.toInt() ?? map.hashCode,
      title: title?.isNotEmpty == true ? title! : (name ?? 'Audio'),
      artist: artist?.isNotEmpty == true ? artist! : '<unknown>',
      durationMs: (map['duration'] as num?)?.toInt() ?? 0,
      path: (map['path'] as String?) ?? '',
      name: name?.isNotEmpty == true ? name! : (title ?? 'audio'),
      uri: map['uri'] as String?,
    );
  }
}

class MusicFolder {
  final String id;
  final String name;
  final int count;

  const MusicFolder({
    required this.id,
    required this.name,
    required this.count,
  });

  factory MusicFolder.fromMap(Map<dynamic, dynamic> map) => MusicFolder(
    id: '${map['id'] ?? ''}',
    name: (map['name'] as String?)?.trim().isNotEmpty == true
        ? (map['name'] as String).trim()
        : 'Music',
    count: (map['count'] as num?)?.toInt() ?? 0,
  );
}

class MusicPickerSheet extends StatefulWidget {
  final bool showHandle;
  final double bottomPadding;
  final ValueChanged<double>? onScrollOffsetChanged;
  final bool allowMultiple;

  const MusicPickerSheet({
    super.key,
    this.showHandle = true,
    this.bottomPadding = 0,
    this.onScrollOffsetChanged,
    this.allowMultiple = false,
  });

  @override
  State<MusicPickerSheet> createState() => _MusicPickerSheetState();
}

class _MusicPickerSheetState extends State<MusicPickerSheet> {
  static const MethodChannel _platform = MethodChannel('freedom/pip');

  final AudioPlayer _player = AudioPlayer();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _loading = true;
  bool _loadingMore = false;
  bool _permissionDenied = false;
  bool _hasMore = true;
  List<MusicTrack> _tracks = [];
  List<MusicFolder> _folders = [];
  String _selectedFolderId = '__all__';
  String _search = '';
  int? _playingTrackId;
  final Set<int> _selectedTrackIds = {};
  Timer? _searchTimer;
  static const int _pageSize = 20;

  @override
  void initState() {
    super.initState();
    _loadTracks();
    _scrollController.addListener(_handleScroll);
    _player.playerStateStream.listen((state) {
      if (!mounted) return;
      if (state.processingState == ProcessingState.completed) {
        setState(() => _playingTrackId = null);
      }
    });
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    _player.dispose();
    super.dispose();
  }

  void _handleScroll() {
    widget.onScrollOffsetChanged?.call(_scrollController.position.pixels);

    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 260) {
      _loadTracks(loadMore: true);
    }
  }

  void _handleSearchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      setState(() => _search = value);
      _loadTracks();
    });
  }

  Future<void> _loadTracks({bool loadMore = false}) async {
    if (loadMore && (_loadingMore || !_hasMore || _loading)) return;
    final granted = await _requestAudioPermission();
    if (!mounted) return;

    if (!granted) {
      setState(() {
        _permissionDenied = true;
        _loading = false;
        _loadingMore = false;
      });
      return;
    }

    setState(() {
      if (loadMore) {
        _loadingMore = true;
      } else {
        _loading = true;
        _hasMore = true;
        _tracks = [];
      }
    });

    try {
      if (!loadMore && _folders.isEmpty) await _loadFolders();
      final rawTracks = await _platform
          .invokeMethod<List<dynamic>>('queryMusic', {
            'limit': _pageSize,
            'offset': loadMore ? _tracks.length : 0,
            'search': _search.trim(),
            if (_selectedFolderId != '__all__') 'folder': _selectedFolderId,
          });
      final tracks = (rawTracks ?? [])
          .whereType<Map<dynamic, dynamic>>()
          .map(MusicTrack.fromMap)
          .where((track) => track.path.isNotEmpty)
          .toList();

      if (!mounted) return;
      setState(() {
        _tracks = loadMore ? [..._tracks, ...tracks] : tracks;
        _hasMore = tracks.length == _pageSize;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _loadFolders() async {
    final rawFolders = await _platform.invokeMethod<List<dynamic>>(
      'queryMusicFolders',
    );
    if (!mounted) return;
    setState(() {
      _folders = (rawFolders ?? [])
          .whereType<Map<dynamic, dynamic>>()
          .map(MusicFolder.fromMap)
          .where((folder) => folder.id.isNotEmpty && folder.count > 0)
          .toList();
    });
  }

  String _label(String uk, String ru, String en) =>
      switch (AppLanguage.instance.code) {
        'uk' => uk,
        'ru' => ru,
        _ => en,
      };

  String get _selectedFolderName {
    if (_selectedFolderId == '__all__') {
      return _label('Уся музика', 'Вся музыка', 'All music');
    }
    for (final folder in _folders) {
      if (folder.id == _selectedFolderId) return folder.name;
    }
    return _label('Уся музика', 'Вся музыка', 'All music');
  }

  Future<void> _showFolderPicker() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        final colors = Theme.of(sheetContext).colorScheme;
        return SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .94,
          child: Column(
            children: [
              Container(
                width: 44,
                height: 5,
                margin: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: colors.onSurface.withValues(alpha: .24),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _label(
                          'Папки з музикою',
                          'Папки с музыкой',
                          'Music folders',
                        ),
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 20),
                  itemCount: _folders.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, index) {
                    final allMusic = index == 0;
                    final folder = allMusic ? null : _folders[index - 1];
                    final id = folder?.id ?? '__all__';
                    final selected = id == _selectedFolderId;
                    return ListTile(
                      selected: selected,
                      selectedTileColor: colors.primary.withValues(alpha: .10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      leading: Icon(
                        allMusic ? Icons.library_music : Icons.folder_rounded,
                        color: selected
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      title: Text(
                        folder?.name ??
                            _label('Уся музика', 'Вся музыка', 'All music'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: selected
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                      trailing: allMusic
                          ? (selected
                                ? Icon(Icons.check, color: colors.primary)
                                : null)
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${folder!.count}',
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                if (selected) ...[
                                  const SizedBox(width: 12),
                                  Icon(Icons.check, color: colors.primary),
                                ],
                              ],
                            ),
                      onTap: () => Navigator.pop(sheetContext, id),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
    if (!mounted || selected == null || selected == _selectedFolderId) return;
    setState(() => _selectedFolderId = selected);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    await _loadTracks();
  }

  Future<bool> _requestAudioPermission() async {
    if (!Platform.isAndroid) return true;

    final audioStatus = await Permission.audio.request();
    if (audioStatus.isGranted || audioStatus.isLimited) return true;

    final storageStatus = await Permission.storage.request();
    return storageStatus.isGranted || storageStatus.isLimited;
  }

  Future<void> _togglePreview(MusicTrack track) async {
    if (_playingTrackId == track.id) {
      await _player.pause();
      if (mounted) setState(() => _playingTrackId = null);
      return;
    }

    try {
      await _player.setAudioSource(AudioSource.file(track.path));
      await _player.play();
      if (mounted) setState(() => _playingTrackId = track.id);
    } catch (_) {
      if (mounted) setState(() => _playingTrackId = null);
    }
  }

  String _durationText(int durationMs) {
    final duration = Duration(milliseconds: durationMs);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String _artistText(MusicTrack track) {
    if (track.artist == '<unknown>') return '<unknown>';
    return track.artist;
  }

  MusicPickerResult _resultFor(MusicTrack track) => MusicPickerResult(
    path: track.path,
    name: track.name,
    durationSeconds: (track.durationMs / 1000).round(),
    id: track.id,
    title: track.title,
    artist: track.artist == '<unknown>' ? null : track.artist,
    uri: track.uri,
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tracks = _tracks;

    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: [
            if (widget.showHandle)
              Container(
                width: 42,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 14),
                decoration: BoxDecoration(
                  color: colors.onSurface.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(999),
                ),
              )
            else
              const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Material(
                color: colors.surfaceContainerHighest.withValues(alpha: .62),
                borderRadius: BorderRadius.circular(18),
                child: ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  leading: const Icon(Icons.folder_rounded),
                  title: Text(
                    _selectedFolderName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  trailing: const Icon(Icons.keyboard_arrow_down_rounded),
                  onTap: _showFolderPicker,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _searchController,
                onChanged: _handleSearchChanged,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: context.tr('search_music'),
                  filled: true,
                  fillColor: colors.surfaceContainerHighest.withValues(
                    alpha: Theme.of(context).brightness == Brightness.dark
                        ? 0.35
                        : 0.7,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _permissionDenied
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          context.tr('music_permission_required'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ),
                    )
                  : tracks.isEmpty
                  ? Center(
                      child: Text(
                        context.tr('no_music'),
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: _scrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        10,
                        0,
                        10,
                        16 + widget.bottomPadding,
                      ),
                      itemCount: tracks.length + (_loadingMore ? 1 : 0),
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        indent: 76,
                        color: colors.outlineVariant.withValues(alpha: 0.5),
                      ),
                      itemBuilder: (context, index) {
                        if (index >= tracks.length) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        final track = tracks[index];
                        final isPlaying = _playingTrackId == track.id;

                        return ListTile(
                          selected: _selectedTrackIds.contains(track.id),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          leading: IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: colors.primary,
                              foregroundColor: colors.onPrimary,
                            ),
                            icon: Icon(
                              isPlaying ? Icons.pause : Icons.play_arrow,
                            ),
                            onPressed: () => _togglePreview(track),
                          ),
                          title: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            '${_artistText(track)} - ${_durationText(track.durationMs)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: widget.allowMultiple
                              ? Checkbox(
                                  value: _selectedTrackIds.contains(track.id),
                                  onChanged: (_) => setState(() {
                                    if (!_selectedTrackIds.add(track.id)) {
                                      _selectedTrackIds.remove(track.id);
                                    }
                                  }),
                                )
                              : null,
                          onTap: () {
                            if (!widget.allowMultiple) {
                              Navigator.pop(context, _resultFor(track));
                              return;
                            }
                            setState(() {
                              if (!_selectedTrackIds.add(track.id)) {
                                _selectedTrackIds.remove(track.id);
                              }
                            });
                          },
                        );
                      },
                    ),
            ),
            if (widget.allowMultiple)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _selectedTrackIds.isEmpty
                          ? null
                          : () => Navigator.pop(
                              context,
                              _tracks
                                  .where(
                                    (track) =>
                                        _selectedTrackIds.contains(track.id),
                                  )
                                  .map(_resultFor)
                                  .toList(),
                            ),
                      icon: const Icon(Icons.playlist_add),
                      label: Text(switch (AppLanguage.instance.code) {
                        'uk' => 'Додати (${_selectedTrackIds.length})',
                        'ru' => 'Добавить (${_selectedTrackIds.length})',
                        _ => 'Add (${_selectedTrackIds.length})',
                      }),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
