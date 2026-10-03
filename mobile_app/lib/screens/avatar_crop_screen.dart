import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';

import '../localization/app_localizations.dart';
import '../services/bottom_nav_visibility_service.dart';

class AvatarCropScreen extends StatefulWidget {
  final String imagePath;

  const AvatarCropScreen({super.key, required this.imagePath});

  @override
  State<AvatarCropScreen> createState() => _AvatarCropScreenState();
}

class _AvatarCropScreenState extends State<AvatarCropScreen> {
  final GlobalKey _cropKey = GlobalKey();
  final TransformationController _transformationController =
      TransformationController();

  double? _aspectRatio;
  bool _saving = false;
  late final bool _wasBottomNavVisible;

  @override
  void initState() {
    super.initState();
    _wasBottomNavVisible = BottomNavVisibilityService.visible.value;
    BottomNavVisibilityService.hide();
    _loadImageSize();
  }

  @override
  void dispose() {
    if (_wasBottomNavVisible) {
      BottomNavVisibilityService.show();
    } else {
      BottomNavVisibilityService.hide();
    }
    _transformationController.dispose();
    super.dispose();
  }

  Future<void> _loadImageSize() async {
    final bytes = await File(widget.imagePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final ratio = frame.image.width / frame.image.height;
    frame.image.dispose();
    codec.dispose();

    if (!mounted) return;
    setState(() => _aspectRatio = ratio);
  }

  Future<void> _save() async {
    final boundary =
        _cropKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || _saving) return;

    setState(() => _saving = true);

    try {
      final logicalWidth = boundary.size.width;
      final pixelRatio = logicalWidth == 0 ? 1.0 : 768 / logicalWidth;
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('Cannot crop avatar');

      final directory = await getTemporaryDirectory();
      final file = File(
        '${directory.path}/avatar-crop-${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);

      if (!mounted) return;
      Navigator.pop(context, file.path);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('avatar_crop_failed'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ratio = _aspectRatio;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: Text(
          context.tr('adjust_avatar'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: ratio == null || _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xff2f80ed),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                minimumSize: const Size(0, 38),
                visualDensity: VisualDensity.compact,
              ),
              child: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(context.tr('save')),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final cropSize = (constraints.maxWidth - 24)
              .clamp(240.0, 480.0)
              .toDouble();

          if (ratio == null) {
            return const Center(child: CircularProgressIndicator());
          }

          final imageWidth = ratio >= 1 ? cropSize * ratio : cropSize;
          final imageHeight = ratio >= 1 ? cropSize : cropSize / ratio;

          return Column(
            children: [
              const Spacer(),
              Center(
                child: SizedBox.square(
                  dimension: cropSize,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        key: _cropKey,
                        child: ClipRect(
                          child: InteractiveViewer(
                            transformationController: _transformationController,
                            constrained: false,
                            minScale: 1,
                            maxScale: 5,
                            alignment: Alignment.center,
                            panEnabled: true,
                            scaleEnabled: true,
                            child: SizedBox(
                              width: imageWidth,
                              height: imageHeight,
                              child: Image.file(
                                File(widget.imagePath),
                                fit: BoxFit.fill,
                                filterQuality: FilterQuality.high,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const IgnorePointer(child: _CircularCropOverlay()),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Text(
                  context.tr('avatar_crop_hint'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 15),
                ),
              ),
              const Spacer(),
            ],
          );
        },
      ),
    );
  }
}

class _CircularCropOverlay extends StatelessWidget {
  const _CircularCropOverlay();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _CircularCropPainter());
  }
}

class _CircularCropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 2;
    final overlay = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: center, radius: radius));

    canvas.drawPath(overlay, Paint()..color = Colors.black54);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
