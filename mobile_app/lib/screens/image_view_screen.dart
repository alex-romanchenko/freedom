import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';
import '../services/bottom_nav_visibility_service.dart';
import '../services/native_file_actions.dart';
import '../services/system_ui_service.dart';
import '../theme/app_theme_controller.dart';
import '../widgets/cached_media.dart';

class ImageViewScreen extends StatefulWidget {
  final String imageUrl;
  final List<String> imageUrls;
  final int initialIndex;
  final Map<String, int> messageIds;
  final Map<String, int> createdAtMs;
  final Future<bool> Function(int messageId)? onDelete;
  final ValueChanged<Map<String, int>>? onShowInChat;
  final Future<void> Function(int messageId)? onForward;

  const ImageViewScreen({
    super.key,
    required this.imageUrl,
    this.imageUrls = const [],
    this.initialIndex = 0,
    this.messageIds = const {},
    this.createdAtMs = const {},
    this.onDelete,
    this.onShowInChat,
    this.onForward,
  });

  /// Keeps the route transparent so the source page is visible while a photo
  /// is dismissed interactively.
  static Route<void> route(ImageViewScreen screen) => PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 130),
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (_, animation, _) =>
        FadeTransition(opacity: animation, child: screen),
  );

  @override
  State<ImageViewScreen> createState() => _ImageViewScreenState();
}

class _ImageViewScreenState extends State<ImageViewScreen>
    with SingleTickerProviderStateMixin {
  late final PageController pageController;
  late List<String> images;
  late int currentIndex;
  bool controlsVisible = true;
  late final bool wasBottomNavVisible;
  late final AnimationController _dragAnimation;
  double _verticalDragDistance = 0;
  int _activePointers = 0;
  bool _isZoomed = false;
  int? _dismissPointer;
  Offset _dismissDragDelta = Offset.zero;
  bool _isVerticalDismissDrag = false;

  @override
  void initState() {
    super.initState();
    images = widget.imageUrls.where((url) => url.isNotEmpty).toSet().toList();
    if (!images.contains(widget.imageUrl)) images.add(widget.imageUrl);
    // The caller's index can refer to a list with duplicated URLs. This
    // screen normalizes that list above, so resolve the selected image again
    // afterwards; otherwise an earlier duplicate shifts the displayed photo.
    final selectedIndex = images.indexOf(widget.imageUrl);
    currentIndex = (selectedIndex >= 0 ? selectedIndex : widget.initialIndex)
        .clamp(0, images.length - 1)
        .toInt();
    pageController = PageController(initialPage: currentIndex);
    _dragAnimation = AnimationController(vsync: this)
      ..addListener(() {
        setState(() => _verticalDragDistance = _dragAnimation.value);
      });
    wasBottomNavVisible = BottomNavVisibilityService.visible.value;
    BottomNavVisibilityService.hide();
    SystemUiService.applyMediaOverlay();
  }

  @override
  void dispose() {
    if (wasBottomNavVisible) {
      BottomNavVisibilityService.show();
    } else {
      BottomNavVisibilityService.hide();
    }
    SystemUiService.applyTheme(isDark: AppThemeController.instance.darkMode);
    pageController.dispose();
    _dragAnimation.dispose();
    super.dispose();
  }

  double get _dismissProgress {
    final height = MediaQuery.sizeOf(context).height;
    return (_verticalDragDistance.abs() / (height * 0.62)).clamp(0.0, 1.0);
  }

  void _animateVerticalDrag(double target, {VoidCallback? onComplete}) {
    _dragAnimation.stop();
    _dragAnimation
      ..value = _verticalDragDistance
      ..animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      ).whenComplete(() {
        if (mounted) onComplete?.call();
      });
  }

  void _finishVerticalDrag(double velocity) {
    final height = MediaQuery.sizeOf(context).height;
    final shouldDismiss =
        _verticalDragDistance.abs() >= height * 0.18 || velocity.abs() >= 700;
    if (!shouldDismiss) {
      _animateVerticalDrag(0);
      return;
    }
    final direction = _verticalDragDistance != 0
        ? _verticalDragDistance.sign
        : velocity.sign;
    _animateVerticalDrag(
      direction * height,
      onComplete: () => Navigator.of(context).pop(),
    );
  }

  String counterText(BuildContext context) {
    final language = AppLanguageScope.of(context).code;
    final current = currentIndex + 1;
    if (language == 'uk') return '$current з ${images.length}';
    if (language == 'ru') return '$current из ${images.length}';
    return '$current of ${images.length}';
  }

  Future<void> selectAction(String value) async {
    final imageUrl = images[currentIndex];
    if (value == 'download') NativeFileActions.downloadUrl(imageUrl);
    if (value == 'share') NativeFileActions.shareText(imageUrl);
    final messageId = widget.messageIds[imageUrl];
    if (value == 'forward' && messageId != null) {
      Navigator.pop(context);
      await widget.onForward?.call(messageId);
      return;
    }
    if (value == 'chat' && messageId != null) {
      Navigator.pop(context);
      widget.onShowInChat?.call({
        'messageId': messageId,
        'createdAtMs': widget.createdAtMs[imageUrl] ?? 0,
      });
    }
    if (value == 'delete' && messageId != null && widget.onDelete != null) {
      final deleted = await widget.onDelete!(messageId);
      if (!mounted || !deleted) return;
      final closeViewer = images.length == 1;
      setState(() {
        images.removeAt(currentIndex);
        if (images.isNotEmpty) {
          currentIndex = currentIndex.clamp(0, images.length - 1).toInt();
        }
      });
      if (closeViewer) {
        Navigator.pop(context);
      } else {
        pageController.jumpToPage(currentIndex);
      }
    }
  }

  Widget buildControls(BuildContext context) {
    return IgnorePointer(
      ignoring: !controlsVisible,
      child: AnimatedOpacity(
        opacity: controlsVisible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            child: Container(
              height: 50,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.52),
                borderRadius: BorderRadius.circular(25),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).backButtonTooltip,
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        counterText(context),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, color: Colors.white),
                    color: Theme.of(context).colorScheme.surface,
                    onSelected: selectAction,
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'share',
                        child: Row(
                          children: [
                            Icon(
                              Icons.share,
                              color:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? Colors.white
                                  : Colors.black87,
                            ),
                            const SizedBox(width: 12),
                            Text(context.tr('share')),
                          ],
                        ),
                      ),
                      if (widget.onForward != null &&
                          widget.messageIds.containsKey(images[currentIndex]))
                        PopupMenuItem(
                          value: 'forward',
                          child: Row(
                            children: [
                              Icon(
                                Icons.send_outlined,
                                color:
                                    Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? Colors.white
                                    : Colors.black87,
                              ),
                              const SizedBox(width: 12),
                              Text(context.tr('forward')),
                            ],
                          ),
                        ),
                      if (widget.messageIds.containsKey(images[currentIndex]))
                        PopupMenuItem(
                          value: 'chat',
                          child: Row(
                            children: [
                              Icon(
                                Icons.visibility_outlined,
                                color:
                                    Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? Colors.white
                                    : Colors.black87,
                              ),
                              const SizedBox(width: 12),
                              Text(switch (AppLanguageScope.of(context).code) {
                                'uk' => 'Показати в чаті',
                                'ru' => 'Показать в чате',
                                _ => 'Show in chat',
                              }),
                            ],
                          ),
                        ),
                      PopupMenuItem(
                        value: 'download',
                        child: Row(
                          children: [
                            Icon(
                              Icons.download,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            const SizedBox(width: 12),
                            Text(context.tr('download')),
                          ],
                        ),
                      ),
                      if (widget.onDelete != null &&
                          widget.messageIds.containsKey(images[currentIndex]))
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              const Icon(
                                Icons.delete_outline,
                                color: Colors.red,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                context.tr('delete'),
                                style: const TextStyle(color: Colors.red),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dismissProgress = _dismissProgress;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 1 - dismissProgress),
            ),
          ),
          Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              final wasMultiTouch = _activePointers > 1;
              _activePointers++;
              if (!wasMultiTouch && _activePointers > 1) setState(() {});
              if (_activePointers == 1 && !_isZoomed) {
                _dismissPointer = event.pointer;
                _dismissDragDelta = Offset.zero;
                _isVerticalDismissDrag = false;
                _dragAnimation.stop();
                _verticalDragDistance = 0;
              } else {
                _dismissPointer = null;
                _isVerticalDismissDrag = false;
                if (_verticalDragDistance != 0) _animateVerticalDrag(0);
              }
            },
            onPointerMove: (event) {
              if (event.pointer != _dismissPointer ||
                  _activePointers != 1 ||
                  _isZoomed) {
                return;
              }
              _dismissDragDelta += event.delta;
              if (!_isVerticalDismissDrag &&
                  _dismissDragDelta.distance > 8) {
                _isVerticalDismissDrag =
                    _dismissDragDelta.dy.abs() > _dismissDragDelta.dx.abs();
              }
              if (_isVerticalDismissDrag) {
                setState(() => _verticalDragDistance = _dismissDragDelta.dy);
              }
            },
            onPointerUp: (event) {
              final wasMultiTouch = _activePointers > 1;
              _activePointers = (_activePointers - 1).clamp(0, 99);
              if (wasMultiTouch && _activePointers <= 1) setState(() {});
              if (event.pointer == _dismissPointer && _isVerticalDismissDrag) {
                _finishVerticalDrag(0);
              }
              _dismissPointer = null;
              _isVerticalDismissDrag = false;
            },
            onPointerCancel: (event) {
              final wasMultiTouch = _activePointers > 1;
              _activePointers = (_activePointers - 1).clamp(0, 99);
              if (wasMultiTouch && _activePointers <= 1) setState(() {});
              if (event.pointer == _dismissPointer && _isVerticalDismissDrag) {
                _animateVerticalDrag(0);
              }
              _dismissPointer = null;
              _isVerticalDismissDrag = false;
            },
            child: Transform.translate(
                offset: Offset(0, _verticalDragDistance),
                child: Transform.scale(
                  scale: 1 - (dismissProgress * 0.12),
                  child: PageView.builder(
                    controller: pageController,
                    physics: _isZoomed || _activePointers > 1
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    itemCount: images.length,
                    onPageChanged: (index) {
                      setState(() => currentIndex = index);
                    },
                    itemBuilder: (context, index) => _GalleryImage(
                      imageUrl: images[index],
                      onTap: () => setState(
                        () => controlsVisible = !controlsVisible,
                      ),
                      onZoomChanged: (value) {
                        if (_isZoomed != value && mounted) {
                          setState(() => _isZoomed = value);
                        }
                      },
                    ),
                  ),
                ),
              ),
          ),
          Opacity(opacity: 1 - dismissProgress, child: buildControls(context)),
        ],
      ),
    );
  }
}

class _GalleryImage extends StatefulWidget {
  final String imageUrl;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoomChanged;

  const _GalleryImage({
    required this.imageUrl,
    required this.onTap,
    required this.onZoomChanged,
  });

  @override
  State<_GalleryImage> createState() => _GalleryImageState();
}

class _GalleryImageState extends State<_GalleryImage> {
  final controller = TransformationController();
  bool zoomed = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void onInteractionUpdate(ScaleUpdateDetails details) {
    final isZoomed = controller.value.getMaxScaleOnAxis() > 1.03;
    if (zoomed != isZoomed && mounted) {
      setState(() => zoomed = isZoomed);
      widget.onZoomChanged(isZoomed);
    }
  }

  void _toggleZoom(TapDownDetails details) {
    final scale = controller.value.getMaxScaleOnAxis();
    if (scale > 1.03) {
      controller.value = Matrix4.identity();
      setState(() => zoomed = false);
      widget.onZoomChanged(false);
      return;
    }
    final point = details.localPosition;
    controller.value = Matrix4.identity()
      ..translate(-point.dx * 1.5, -point.dy * 1.5)
      ..scale(2.5);
    setState(() => zoomed = true);
    widget.onZoomChanged(true);
  }

  @override
  Widget build(BuildContext context) {
    TapDownDetails? doubleTapDetails;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onDoubleTapDown: (details) => doubleTapDetails = details,
      onDoubleTap: () {
        final details = doubleTapDetails;
        if (details != null) _toggleZoom(details);
      },
      child: InteractiveViewer(
        transformationController: controller,
        minScale: 1,
        maxScale: 5,
        panEnabled: zoomed,
        scaleEnabled: true,
        boundaryMargin: EdgeInsets.zero,
        onInteractionUpdate: onInteractionUpdate,
        child: SizedBox.expand(
          child: Center(
            child: CachedAppImage(
              imageUrl: widget.imageUrl,
              fit: BoxFit.contain,
              memCacheWidth: 1440,
            ),
          ),
        ),
      ),
    );
  }
}
