import 'dart:async';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';
import '../services/giphy_service.dart';

class SimpleEmojiPicker extends StatelessWidget {
  final ValueChanged<String> onEmojiSelected;
  final ValueChanged<GiphyGif>? onGifSelected;
  final ValueChanged<List<GiphyGif>>? onGifSearchRequested;
  final bool startOnGif;
  final bool gifSearchExpanded;
  final double height;

  const SimpleEmojiPicker({
    super.key,
    required this.onEmojiSelected,
    this.onGifSelected,
    this.onGifSearchRequested,
    this.startOnGif = false,
    this.gifSearchExpanded = false,
    this.height = 360,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark ? const Color(0xff171717) : Colors.white;
    final iconColor = isDark ? const Color(0xffd4d4d4) : const Color(0xff64748b);
    final strings = _GifStrings.forLanguage(AppLanguageScope.of(context).code);

    if (onGifSelected == null) {
      return _emojiPicker(background, iconColor, height);
    }

    return SizedBox(
      height: height,
      child: DefaultTabController(
        length: 2,
        initialIndex: startOnGif ? 1 : 0,
        child: Column(
          children: [
            Expanded(
              child: TabBarView(
                children: [
                  _emojiPicker(background, iconColor, double.infinity),
                  _GifPicker(
                    onSelected: onGifSelected!,
                    strings: strings,
                    onSearchRequested: gifSearchExpanded
                        ? null
                        : onGifSearchRequested,
                  ),
                ],
              ),
            ),
            Container(
              color: background,
              child: TabBar(
                labelColor: const Color(0xff2563eb),
                unselectedLabelColor: iconColor,
                indicatorColor: const Color(0xff2563eb),
                tabs: [Tab(text: strings.emoji), const Tab(text: 'GIPHY')],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emojiPicker(Color background, Color iconColor, double pickerHeight) {
    return LayoutBuilder(
      builder: (context, constraints) => EmojiPicker(
        onEmojiSelected: (_, emoji) => onEmojiSelected(emoji.emoji),
        onBackspacePressed: null,
        config: Config(
          height: pickerHeight.isFinite ? pickerHeight : constraints.maxHeight,
          emojiViewConfig: EmojiViewConfig(
            columns: 8,
            emojiSizeMax: 28,
            backgroundColor: background,
          ),
          categoryViewConfig: CategoryViewConfig(
            initCategory: Category.SMILEYS,
            backgroundColor: background,
            indicatorColor: const Color(0xff2563eb),
            iconColor: iconColor,
            iconColorSelected: const Color(0xff2563eb),
          ),
          searchViewConfig: SearchViewConfig(
            backgroundColor: background,
            buttonIconColor: const Color(0xff2563eb),
          ),
          bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
        ),
      ),
    );
  }
}

class _GifPicker extends StatefulWidget {
  final ValueChanged<GiphyGif> onSelected;
  final _GifStrings strings;
  final ValueChanged<List<GiphyGif>>? onSearchRequested;
  final bool autoFocusSearch;
  final List<GiphyGif> initialGifs;

  const _GifPicker({
    required this.onSelected,
    required this.strings,
    this.onSearchRequested,
    this.autoFocusSearch = false,
    this.initialGifs = const [],
  });

  @override
  State<_GifPicker> createState() => _GifPickerState();
}

class _GifPickerState extends State<_GifPicker> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  Timer? _debounce;
  List<GiphyGif> _gifs = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _gifs = widget.initialGifs;
    _loading = _gifs.isEmpty;
    if (_gifs.isEmpty) _loadTrending();
    if (widget.autoFocusSearch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadTrending() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final gifs = await GiphyService().trending();
      if (mounted) setState(() => _gifs = gifs);
    } catch (_) {
      if (mounted) setState(() => _error = widget.strings.loadError);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final query = value.trim();
      if (query.isEmpty) return _loadTrending();
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        final gifs = await GiphyService().search(query);
        if (mounted && _searchController.text.trim() == query) {
          setState(() => _gifs = gifs);
        }
      } catch (_) {
        if (mounted) setState(() => _error = widget.strings.loadError);
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark ? const Color(0xff171717) : Colors.white;
    final fieldColor = isDark ? const Color(0xff252525) : const Color(0xfff1f5f9);
    final textColor = isDark ? Colors.white : const Color(0xff172033);

    return Container(
      color: background,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              onTap: () => widget.onSearchRequested?.call(_gifs),
              onChanged: _onChanged,
              style: TextStyle(color: textColor),
              decoration: InputDecoration(
                isDense: true,
                hintText: widget.strings.search,
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: fieldColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(child: _buildContent(textColor)),
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text(
              'Powered by GIPHY',
              style: TextStyle(fontSize: 10, color: textColor.withOpacity(0.55)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(Color textColor) {
    if (_loading && _gifs.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _gifs.isEmpty) {
      return Center(child: Text(_error!, style: TextStyle(color: textColor)));
    }
    if (_gifs.isEmpty) {
      return Center(
        child: Text(widget.strings.empty, style: TextStyle(color: textColor)),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
        childAspectRatio: 1.15,
      ),
      itemCount: _gifs.length,
      itemBuilder: (context, index) {
        final gif = _gifs[index];
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => widget.onSelected(gif),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.network(
                gif.previewUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xff374151)),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Full-height GIPHY search used above the chat when the user taps search.
class GifSearchOverlay extends StatelessWidget {
  final ValueChanged<GiphyGif> onSelected;
  final List<GiphyGif> initialGifs;

  const GifSearchOverlay({
    super.key,
    required this.onSelected,
    this.initialGifs = const [],
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final strings = _GifStrings.forLanguage(AppLanguageScope.of(context).code);
    return Material(
      color: isDark ? const Color(0xff171717) : Colors.white,
      child: SizedBox.expand(
        child: _GifPicker(
          onSelected: onSelected,
          strings: strings,
          autoFocusSearch: true,
          initialGifs: initialGifs,
        ),
      ),
    );
  }
}

class _GifStrings {
  final String emoji;
  final String search;
  final String loadError;
  final String empty;

  const _GifStrings({
    required this.emoji,
    required this.search,
    required this.loadError,
    required this.empty,
  });

  factory _GifStrings.forLanguage(String code) {
    switch (code) {
      case 'ru':
        return const _GifStrings(
          emoji: 'Эмодзи',
          search: 'Поиск GIF',
          loadError: 'Не удалось загрузить GIF',
          empty: 'GIF не найдены',
        );
      case 'en':
        return const _GifStrings(
          emoji: 'Emoji',
          search: 'Search GIFs',
          loadError: 'Could not load GIFs',
          empty: 'No GIFs found',
        );
      default:
        return const _GifStrings(
          emoji: 'Емодзі',
          search: 'Пошук GIF',
          loadError: 'Не вдалося завантажити GIF',
          empty: 'GIF не знайдено',
        );
    }
  }
}
