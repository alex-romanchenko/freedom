import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../localization/app_localizations.dart';

enum FilePickerSheetAction { browse, file }

class FilePickerSheetResult {
  final FilePickerSheetAction action;
  final String? path;
  final String? name;

  const FilePickerSheetResult._({required this.action, this.path, this.name});

  const FilePickerSheetResult.browse()
    : this._(action: FilePickerSheetAction.browse);

  const FilePickerSheetResult.file({required String path, required String name})
    : this._(action: FilePickerSheetAction.file, path: path, name: name);
}

class RecentFileItem {
  final int id;
  final String path;
  final String name;
  final String? mime;
  final int size;

  const RecentFileItem({
    required this.id,
    required this.path,
    required this.name,
    this.mime,
    required this.size,
  });

  factory RecentFileItem.fromMap(Map<dynamic, dynamic> map) {
    final path = (map['path'] as String?) ?? '';
    final name = (map['name'] as String?) ?? path.split('/').last;

    return RecentFileItem(
      id: (map['id'] as num?)?.toInt() ?? map.hashCode,
      path: path,
      name: name,
      mime: map['mime'] as String?,
      size: (map['size'] as num?)?.toInt() ?? 0,
    );
  }
}

class FilePickerSheet extends StatefulWidget {
  final bool showHandle;
  final double bottomPadding;
  final ValueChanged<double>? onScrollOffsetChanged;

  const FilePickerSheet({
    super.key,
    this.showHandle = true,
    this.bottomPadding = 0,
    this.onScrollOffsetChanged,
  });

  @override
  State<FilePickerSheet> createState() => _FilePickerSheetState();
}

class _FilePickerSheetState extends State<FilePickerSheet> {
  static const MethodChannel _platform = MethodChannel('freedom/pip');

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _loading = true;
  bool _loadingMore = false;
  bool _permissionDenied = false;
  bool _hasMore = true;
  String _search = '';
  List<RecentFileItem> _files = [];
  Timer? _searchTimer;
  static const int _pageSize = 20;

  @override
  void initState() {
    super.initState();
    _loadFiles();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    widget.onScrollOffsetChanged?.call(_scrollController.position.pixels);

    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 260) {
      _loadFiles(loadMore: true);
    }
  }

  void _handleSearchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      setState(() => _search = value);
      _loadFiles();
    });
  }

  Future<void> _loadFiles({bool loadMore = false}) async {
    if (loadMore && (_loadingMore || !_hasMore || _loading)) return;
    final granted = await _requestFilePermission();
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
        _files = [];
      }
    });

    try {
      final rawFiles = await _platform
          .invokeMethod<List<dynamic>>('queryFiles', {
            'limit': _pageSize,
            'offset': loadMore ? _files.length : 0,
            'search': _search.trim(),
          });
      final files = (rawFiles ?? [])
          .whereType<Map<dynamic, dynamic>>()
          .map(RecentFileItem.fromMap)
          .where((file) => file.path.isNotEmpty && file.name.isNotEmpty)
          .toList();

      if (!mounted) return;
      setState(() {
        _files = loadMore ? [..._files, ...files] : files;
        _hasMore = files.length == _pageSize;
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

  Future<bool> _requestFilePermission() async {
    if (!Platform.isAndroid) return true;

    final storage = await Permission.storage.request();
    if (storage.isGranted || storage.isLimited) return true;

    final photos = await Permission.photos.request();
    final videos = await Permission.videos.request();
    return photos.isGranted ||
        photos.isLimited ||
        videos.isGranted ||
        videos.isLimited;
  }

  String _formatFileSize(int size) {
    if (size <= 0) return '';
    const units = ['B', 'KB', 'MB', 'GB'];
    double value = size.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(value >= 10 || unit == 0 ? 0 : 1)} ${units[unit]}';
  }

  IconData _fileIcon(RecentFileItem file) {
    final name = file.name.toLowerCase();
    final mime = (file.mime ?? '').toLowerCase();
    if (mime.contains('pdf') || name.endsWith('.pdf')) {
      return Icons.picture_as_pdf;
    }
    if (mime.contains('zip') ||
        name.endsWith('.zip') ||
        name.endsWith('.rar') ||
        name.endsWith('.7z')) {
      return Icons.folder_zip_outlined;
    }
    if (name.endsWith('.apk')) return Icons.android;
    if (mime.contains('word') ||
        name.endsWith('.doc') ||
        name.endsWith('.docx')) {
      return Icons.article_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  Widget _browseTile(ColorScheme colors) {
    return ListTile(
      leading: CircleAvatar(
        radius: 27,
        backgroundColor: Colors.green.withValues(alpha: 0.18),
        foregroundColor: Colors.green.shade600,
        child: const Icon(Icons.storage),
      ),
      title: Text(
        context.tr('internal_storage'),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: Text(context.tr('browse_file_system')),
      onTap: () => Navigator.pop(context, const FilePickerSheetResult.browse()),
    );
  }

  Widget _fileTile(RecentFileItem file, ColorScheme colors) {
    return ListTile(
      leading: CircleAvatar(
        radius: 25,
        backgroundColor: colors.primary.withValues(alpha: 0.13),
        foregroundColor: colors.primary,
        child: Icon(_fileIcon(file)),
      ),
      title: Text(
        file.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: Text(_formatFileSize(file.size)),
      onTap: () {
        Navigator.pop(
          context,
          FilePickerSheetResult.file(path: file.path, name: file.name),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final files = _files;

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
            Card(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              elevation: 0,
              color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: _browseTile(colors),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _searchController,
                onChanged: _handleSearchChanged,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: context.tr('search_files'),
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
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  context.tr('recent_files'),
                  style: TextStyle(
                    color: colors.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _permissionDenied
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          context.tr('files_permission_required'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ),
                    )
                  : files.isEmpty
                  ? Center(
                      child: Text(
                        context.tr('no_files'),
                        style: TextStyle(color: colors.onSurfaceVariant),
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
                      itemCount: files.length + (_loadingMore ? 1 : 0),
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        indent: 78,
                        color: colors.outlineVariant.withValues(alpha: 0.45),
                      ),
                      itemBuilder: (context, index) {
                        if (index >= files.length) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        return _fileTile(files[index], colors);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
