import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../localization/app_localizations.dart';

enum GalleryPickerAction { media, camera }

class GallerySelectedMedia {
  final String path;
  final bool isVideo;

  const GallerySelectedMedia({required this.path, required this.isVideo});
}

class GalleryPickerResult {
  final GalleryPickerAction action;
  final List<GallerySelectedMedia> media;

  const GalleryPickerResult._({required this.action, this.media = const []});

  const GalleryPickerResult.camera()
    : this._(action: GalleryPickerAction.camera);

  const GalleryPickerResult.media({required List<GallerySelectedMedia> media})
    : this._(action: GalleryPickerAction.media, media: media);
}

class GalleryMediaItem {
  final int id;
  final String path;
  final String contentUri;
  final String name;
  final String? thumbnailPath;
  final bool isVideo;
  final int durationMs;

  const GalleryMediaItem({
    required this.id,
    required this.path,
    required this.contentUri,
    required this.name,
    required this.thumbnailPath,
    required this.isVideo,
    required this.durationMs,
  });

  factory GalleryMediaItem.fromMap(Map<dynamic, dynamic> map) {
    final path = (map['path'] as String?) ?? '';
    final isVideo = map['isVideo'] == true;
    final thumbnailPath = map['thumbnailPath'] as String?;

    return GalleryMediaItem(
      id: (map['id'] as num?)?.toInt() ?? map.hashCode,
      path: path,
      contentUri: (map['contentUri'] as String?) ?? '',
      name: (map['name'] as String?) ?? '',
      thumbnailPath: isVideo ? thumbnailPath : (thumbnailPath ?? path),
      isVideo: isVideo,
      durationMs: (map['duration'] as num?)?.toInt() ?? 0,
    );
  }
}

class GalleryAlbum {
  final String id;
  final String name;
  final int count;

  const GalleryAlbum({
    required this.id,
    required this.name,
    required this.count,
  });

  factory GalleryAlbum.fromMap(Map<dynamic, dynamic> map) {
    return GalleryAlbum(
      id: '${map['id'] ?? ''}',
      name: (map['name'] as String?)?.trim().isNotEmpty == true
          ? (map['name'] as String).trim()
          : 'Gallery',
      count: (map['count'] as num?)?.toInt() ?? 0,
    );
  }
}

class GalleryPickerSheet extends StatefulWidget {
  final bool showHandle;
  final double bottomPadding;
  final int? maxSelection;
  final ValueChanged<double>? onScrollOffsetChanged;
  final ValueChanged<int>? onSelectionCountChanged;

  const GalleryPickerSheet({
    super.key,
    this.showHandle = true,
    this.bottomPadding = 0,
    this.maxSelection,
    this.onScrollOffsetChanged,
    this.onSelectionCountChanged,
  });

  @override
  State<GalleryPickerSheet> createState() => _GalleryPickerSheetState();
}

class LazyGalleryThumbnail extends StatefulWidget {
  final int id;
  final String path;
  final String contentUri;
  final bool isVideo;
  final Widget placeholder;

  const LazyGalleryThumbnail({
    super.key,
    required this.id,
    required this.path,
    required this.contentUri,
    required this.isVideo,
    required this.placeholder,
  });

  @override
  State<LazyGalleryThumbnail> createState() => _LazyGalleryThumbnailState();
}

class _LazyGalleryThumbnailState extends State<LazyGalleryThumbnail> {
  static const MethodChannel _platform = MethodChannel('freedom/pip');
  String? thumbnailPath;
  bool requested = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadThumbnail());
  }

  Future<void> _loadThumbnail() async {
    if (requested) return;
    requested = true;
    try {
      final path = await _platform.invokeMethod<String>('galleryThumbnail', {
        'id': widget.id,
        'path': widget.path,
        'contentUri': widget.contentUri,
        'isVideo': widget.isVideo,
      });
      if (!mounted || path == null || path.isEmpty) return;
      setState(() => thumbnailPath = path);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final path = thumbnailPath;
    if (path == null) return widget.placeholder;
    return Image.file(
      File(path),
      fit: BoxFit.cover,
      cacheWidth: 360,
      errorBuilder: (_, _, _) => widget.placeholder,
    );
  }
}

class _GalleryPickerSheetState extends State<GalleryPickerSheet> {
  static const MethodChannel _platform = MethodChannel('freedom/pip');

  bool _loading = true;
  bool _loadingMore = false;
  bool _permissionDenied = false;
  bool _hasMore = true;
  bool _preparingSelection = false;
  List<GalleryMediaItem> _items = [];
  List<GalleryAlbum> _albums = [];
  String _selectedAlbumId = '__all__';
  final Map<String, GalleryMediaItem> _selectedItems = {};
  final ScrollController _scrollController = ScrollController();
  static const int _pageSize = 20;

  @override
  void initState() {
    super.initState();
    _loadMedia();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    widget.onScrollOffsetChanged?.call(_scrollController.position.pixels);

    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 420) {
      _loadMedia(loadMore: true);
    }
  }

  Future<void> _loadMedia({bool loadMore = false}) async {
    if (loadMore && (_loadingMore || !_hasMore || _loading)) return;
    final granted = await _requestGalleryPermission();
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
        _items = [];
      }
    });

    try {
      if (!loadMore && _albums.isEmpty) {
        await _loadAlbums();
      }
      final rawItems = await _platform
          .invokeMethod<List<dynamic>>('queryGallery', {
            'limit': _pageSize,
            'offset': loadMore ? _items.length : 0,
            if (_selectedAlbumId != '__all__') 'albumId': _selectedAlbumId,
          });
      final items = (rawItems ?? [])
          .whereType<Map<dynamic, dynamic>>()
          .map(GalleryMediaItem.fromMap)
          .where((item) => item.path.isNotEmpty)
          .toList();

      if (!mounted) return;
      setState(() {
        _items = loadMore ? [..._items, ...items] : items;
        _hasMore = items.length == _pageSize;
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

  Future<void> _loadAlbums() async {
    final rawAlbums = await _platform.invokeMethod<List<dynamic>>(
      'queryGalleryAlbums',
    );
    if (!mounted) return;
    setState(() {
      _albums = (rawAlbums ?? [])
          .whereType<Map<dynamic, dynamic>>()
          .map(GalleryAlbum.fromMap)
          .where((album) => album.id.isNotEmpty && album.count > 0)
          .toList();
    });
  }

  void _selectAlbum(String? albumId) {
    if (albumId == null || albumId == _selectedAlbumId) return;
    setState(() => _selectedAlbumId = albumId);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    widget.onScrollOffsetChanged?.call(0);
    _loadMedia();
  }

  Future<bool> _requestGalleryPermission() async {
    if (!Platform.isAndroid) return true;

    final photos = await Permission.photos.request();
    final videos = await Permission.videos.request();

    if ((photos.isGranted || photos.isLimited) &&
        (videos.isGranted || videos.isLimited)) {
      return true;
    }

    final storage = await Permission.storage.request();
    return storage.isGranted || storage.isLimited;
  }

  Future<bool> _requestMediaPermission(GalleryMediaItem item) async {
    if (!Platform.isAndroid) return true;
    final permission = item.isVideo ? Permission.videos : Permission.photos;
    final status = await permission.request();
    if (status.isGranted || status.isLimited) return true;
    final storage = await Permission.storage.request();
    return storage.isGranted || storage.isLimited;
  }

  String _durationText(int durationMs) {
    final duration = Duration(milliseconds: durationMs);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Widget _cameraTile(ColorScheme colors) {
    return InkWell(
      onTap: () => Navigator.pop(context, const GalleryPickerResult.camera()),
      child: Container(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.65),
        child: Icon(
          Icons.photo_camera,
          size: 38,
          color: colors.onSurface.withValues(alpha: 0.8),
        ),
      ),
    );
  }

  Widget _mediaTile(GalleryMediaItem item, ColorScheme colors) {
    final thumbnailPath = item.thumbnailPath;
    final hasThumbnail = thumbnailPath != null && thumbnailPath.isNotEmpty;
    final itemKey = item.contentUri.isNotEmpty ? item.contentUri : item.path;
    final isSelected = _selectedItems.containsKey(itemKey);
    final selectedIndex = _selectedItems.keys.toList().indexOf(itemKey) + 1;

    return InkWell(
      onTap: () async {
        if (!await _requestMediaPermission(item) || !mounted) return;
        setState(() {
          if (isSelected) {
            _selectedItems.remove(itemKey);
          } else {
            final maxSelection = widget.maxSelection;
            if (maxSelection == 1) {
              _selectedItems.clear();
            } else if (maxSelection != null &&
                _selectedItems.length >= maxSelection) {
              return;
            }
            _selectedItems[itemKey] = item;
          }
        });
        widget.onSelectionCountChanged?.call(_selectedItems.length);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasThumbnail && item.contentUri.isEmpty)
            Image.file(
              File(thumbnailPath),
              fit: BoxFit.cover,
              cacheWidth: 360,
              errorBuilder: (_, _, _) => _placeholderTile(item, colors),
            )
          else if (item.contentUri.isNotEmpty)
            LazyGalleryThumbnail(
              id: item.id,
              path: item.path,
              contentUri: item.contentUri,
              isVideo: item.isVideo,
              placeholder: _placeholderTile(item, colors),
            )
          else
            _placeholderTile(item, colors),
          if (item.isVideo) ...[
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.42),
                    ],
                  ),
                ),
              ),
            ),
            const Center(
              child: Icon(
                Icons.play_circle_fill,
                size: 34,
                color: Colors.white,
              ),
            ),
            Positioned(
              right: 6,
              bottom: 5,
              child: Text(
                _durationText(item.durationMs),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  shadows: [Shadow(blurRadius: 4)],
                ),
              ),
            ),
          ],
          Positioned(
            top: 6,
            right: 6,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: isSelected
                    ? colors.primary
                    : Colors.black.withValues(alpha: 0.18),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              alignment: Alignment.center,
              child: isSelected
                  ? Text(
                      selectedIndex.toString(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _sendSelected() async {
    if (_selectedItems.isEmpty || _preparingSelection) return;
    setState(() => _preparingSelection = true);

    try {
      final selected = <GallerySelectedMedia>[];
      for (final item in _selectedItems.values) {
        var readablePath = item.path;
        if (item.contentUri.isNotEmpty) {
          readablePath =
              await _platform.invokeMethod<String>('copyGalleryMediaToCache', {
                'id': item.id,
                'contentUri': item.contentUri,
                'name': item.name,
                'isVideo': item.isVideo,
              }) ??
              '';
        }
        if (readablePath.isEmpty) {
          throw const FileSystemException('Unable to read selected media');
        }
        selected.add(
          GallerySelectedMedia(path: readablePath, isVideo: item.isVideo),
        );
      }

      if (!mounted) return;
      Navigator.pop(context, GalleryPickerResult.media(media: selected));
    } catch (error) {
      if (!mounted) return;
      setState(() => _preparingSelection = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${context.tr('error')}: $error')));
    }
  }

  Widget _albumPicker(ColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(18),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: _selectedAlbumId,
            isExpanded: true,
            borderRadius: BorderRadius.circular(18),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            items: [
              DropdownMenuItem(
                value: '__all__',
                child: Text(
                  context.tr('gallery'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              ..._albums.map(
                (album) => DropdownMenuItem(
                  value: album.id,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          album.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        album.count.toString(),
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            onChanged: _selectAlbum,
          ),
        ),
      ),
    );
  }

  Widget _placeholderTile(GalleryMediaItem item, ColorScheme colors) {
    return Container(
      color: colors.surfaceContainerHighest,
      child: Icon(
        item.isVideo ? Icons.videocam : Icons.broken_image_outlined,
        size: 34,
        color: colors.onSurfaceVariant,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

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
                margin: const EdgeInsets.only(top: 10, bottom: 12),
                decoration: BoxDecoration(
                  color: colors.onSurface.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(999),
                ),
              )
            else
              const SizedBox(height: 10),
            _albumPicker(colors),
            Expanded(
              child: Stack(
                children: [
                  _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _permissionDenied
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              context.tr('gallery_permission_required'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ),
                        )
                      : GridView.builder(
                          controller: _scrollController,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            2,
                            0,
                            2,
                            widget.bottomPadding +
                                (_selectedItems.isEmpty ? 2 : 76),
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                crossAxisSpacing: 2,
                                mainAxisSpacing: 2,
                              ),
                          itemCount: _items.length + 1,
                          itemBuilder: (context, index) {
                            if (index == 0) return _cameraTile(colors);
                            return _mediaTile(_items[index - 1], colors);
                          },
                        ),
                  if (_loadingMore)
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 8,
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (_selectedItems.isNotEmpty)
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 12,
                      child: ElevatedButton.icon(
                        onPressed: _preparingSelection ? null : _sendSelected,
                        icon: _preparingSelection
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.send),
                        label: Text(
                          '${context.tr('send')} (${_selectedItems.length})',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
