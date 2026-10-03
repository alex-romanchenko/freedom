import 'dart:ui';

import 'package:flutter/material.dart';

import 'cached_media.dart';

class PinchZoomPreview extends StatefulWidget {
  final String imageUrl;
  final Widget child;
  final VoidCallback onTap;
  final BorderRadius borderRadius;

  const PinchZoomPreview({
    super.key,
    required this.imageUrl,
    required this.child,
    required this.onTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
  });

  @override
  State<PinchZoomPreview> createState() => _PinchZoomPreviewState();
}

class _PinchZoomPreviewState extends State<PinchZoomPreview>
    with SingleTickerProviderStateMixin {
  OverlayEntry? _overlayEntry;
  late final AnimationController _returnController;

  Rect _sourceRect = Rect.zero;
  Offset _activationFocal = Offset.zero;
  Offset _translation = Offset.zero;
  double _activationGestureScale = 1;
  double _scale = 1;
  bool _previewActive = false;

  @override
  void initState() {
    super.initState();
    _returnController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 170),
    );
  }

  @override
  void dispose() {
    _overlayEntry?.remove();
    _returnController.dispose();
    super.dispose();
  }

  void _activatePreview(ScaleUpdateDetails details) {
    final sourceBox = context.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    if (sourceBox == null || overlayBox == null || !sourceBox.hasSize) return;

    final topLeft = sourceBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    _sourceRect = topLeft & sourceBox.size;
    _activationFocal = details.focalPoint;
    _activationGestureScale = details.scale == 0 ? 1 : details.scale;
    _translation = Offset.zero;
    _scale = 1;
    _previewActive = true;

    _overlayEntry = OverlayEntry(builder: _buildOverlay);
    overlay.insert(_overlayEntry!);
    if (mounted) setState(() {});
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    if (!_previewActive && details.pointerCount >= 2) {
      _activatePreview(details);
    }
    if (!_previewActive || details.pointerCount < 2) return;

    _scale = (details.scale / _activationGestureScale).clamp(1.0, 4.5);
    _translation = details.focalPoint - _activationFocal;
    _overlayEntry?.markNeedsBuild();
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    if (!_previewActive) return;

    final startScale = _scale;
    final startTranslation = _translation;
    _returnController
      ..stop()
      ..reset();

    void animateBack() {
      final value = Curves.easeOutCubic.transform(_returnController.value);
      _scale = lerpDouble(startScale, 1, value) ?? 1;
      _translation = Offset.lerp(startTranslation, Offset.zero, value)!;
      _overlayEntry?.markNeedsBuild();
    }

    late AnimationStatusListener statusListener;
    statusListener = (status) {
      if (status != AnimationStatus.completed) return;
      _returnController.removeListener(animateBack);
      _returnController.removeStatusListener(statusListener);
      _removePreview();
    };
    _returnController.addListener(animateBack);
    _returnController.addStatusListener(statusListener);
    _returnController.forward();
  }

  void _removePreview() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    _previewActive = false;
    _scale = 1;
    _translation = Offset.zero;
    if (mounted) setState(() {});
  }

  Widget _buildOverlay(BuildContext context) {
    final localFocal = _activationFocal - _sourceRect.topLeft;
    final alignment = Alignment(
      ((localFocal.dx / _sourceRect.width) * 2 - 1).clamp(-1.0, 1.0),
      ((localFocal.dy / _sourceRect.height) * 2 - 1).clamp(-1.0, 1.0),
    );
    final scrimOpacity = ((_scale - 1) / 0.65).clamp(0.0, 0.82);

    return IgnorePointer(
      child: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black.withValues(alpha: scrimOpacity),
            ),
          ),
          Positioned.fromRect(
            rect: _sourceRect,
            child: Transform.translate(
              offset: _translation,
              child: Transform.scale(
                scale: _scale,
                alignment: alignment,
                child: ClipRRect(
                  borderRadius: widget.borderRadius,
                  child: CachedAppImage(
                    imageUrl: widget.imageUrl,
                    width: _sourceRect.width,
                    height: _sourceRect.height,
                    memCacheWidth: 1440,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onScaleUpdate: _handleScaleUpdate,
      onScaleEnd: _handleScaleEnd,
      child: Opacity(opacity: _previewActive ? 0 : 1, child: widget.child),
    );
  }
}
