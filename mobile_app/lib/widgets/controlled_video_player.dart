import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class ControlledVideoPlayer extends StatefulWidget {
  final String videoUrl;
  final bool autoplay;
  final bool fullscreen;
  final Duration initialPosition;
  final VoidCallback? onFullscreen;
  final void Function(Duration position, bool wasPlaying)?
  onFullscreenAtPosition;
  final double? previewAspectRatio;
  final VoidCallback? onTapOutsidePlay;
  final bool enabled;
  final bool loadPreviewFrame;

  const ControlledVideoPlayer({
    super.key,
    required this.videoUrl,
    this.autoplay = false,
    this.fullscreen = false,
    this.initialPosition = Duration.zero,
    this.onFullscreen,
    this.onFullscreenAtPosition,
    this.previewAspectRatio,
    this.onTapOutsidePlay,
    this.enabled = true,
    this.loadPreviewFrame = false,
  });

  @override
  State<ControlledVideoPlayer> createState() => _ControlledVideoPlayerState();
}

class _ControlledVideoPlayerState extends State<ControlledVideoPlayer> {
  VideoPlayerController? _controller;
  Future<void>? _initializeFuture;
  String? error;
  DateTime? _lastUiUpdateAt;
  Timer? _controlsHideTimer;
  bool _controlsVisible = true;
  ValueListenable<TickerModeData>? _tickerModeNotifier;
  bool _subtreeActive = true;
  int _controllerGeneration = 0;

  bool get _canInitialize => widget.enabled && _subtreeActive;

  @override
  void initState() {
    super.initState();

    if (widget.fullscreen || widget.autoplay || widget.loadPreviewFrame) {
      unawaited(_ensureInitialized());
    }
    if (widget.fullscreen) _scheduleControlsHide();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final notifier = TickerMode.getValuesNotifier(context);
    if (identical(notifier, _tickerModeNotifier)) return;
    _tickerModeNotifier?.removeListener(_handleTickerModeChanged);
    _tickerModeNotifier = notifier;
    _subtreeActive = notifier.value.enabled;
    notifier.addListener(_handleTickerModeChanged);
    if (!_subtreeActive) _releaseController();
  }

  @override
  void didUpdateWidget(covariant ControlledVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl ||
        (oldWidget.enabled && !widget.enabled)) {
      _releaseController();
    }
    if (_canInitialize &&
        (widget.fullscreen || widget.autoplay || widget.loadPreviewFrame) &&
        _controller == null) {
      unawaited(_ensureInitialized());
    }
  }

  void _handleTickerModeChanged() {
    final active = _tickerModeNotifier?.value.enabled ?? true;
    if (_subtreeActive == active) return;
    _subtreeActive = active;
    if (!active) {
      final controller = _controller;
      if (widget.loadPreviewFrame && controller?.value.isInitialized == true) {
        unawaited(controller!.pause());
        return;
      }
      _releaseController(notify: true);
      return;
    }
    if (mounted) setState(() {});
    if (_canInitialize &&
        (widget.fullscreen || widget.autoplay || widget.loadPreviewFrame)) {
      unawaited(_ensureInitialized());
    }
  }

  void _releaseController({bool notify = false}) {
    _controllerGeneration++;
    final controller = _controller;
    _controller = null;
    _initializeFuture = null;
    _lastUiUpdateAt = null;
    if (controller != null) {
      controller.removeListener(handleVideoChanged);
      unawaited(controller.pause());
      unawaited(controller.dispose());
    }
    if (notify && mounted) setState(() {});
  }

  Future<void> _ensureInitialized() {
    if (!_canInitialize) return Future<void>.value();
    final existing = _initializeFuture;
    if (existing != null) return existing;

    final generation = ++_controllerGeneration;
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.videoUrl),
    )..addListener(handleVideoChanged);
    _controller = controller;

    _initializeFuture = controller
        .initialize()
        .then((_) async {
          if (!mounted ||
              generation != _controllerGeneration ||
              !identical(controller, _controller)) {
            return;
          }
          if (widget.initialPosition > Duration.zero) {
            await controller.seekTo(widget.initialPosition);
          }
          setState(() {});
          if (widget.autoplay) controller.play();
        })
        .catchError((Object e) {
          if (!mounted ||
              generation != _controllerGeneration ||
              !identical(controller, _controller)) {
            return;
          }
          setState(() {
            error = e.toString();
          });
        });

    if (mounted) setState(() {});
    return _initializeFuture!;
  }

  void handleVideoChanged() {
    if (!mounted) return;

    final now = DateTime.now();
    final last = _lastUiUpdateAt;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 350)) {
      return;
    }

    _lastUiUpdateAt = now;
    setState(() {});
  }

  @override
  void dispose() {
    _controlsHideTimer?.cancel();
    _tickerModeNotifier?.removeListener(_handleTickerModeChanged);
    _releaseController();
    super.dispose();
  }

  String formatDuration(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void togglePlay() {
    if (!_canInitialize) return;
    final controller = _controller;
    if (controller == null) {
      unawaited(
        _ensureInitialized().then((_) {
          if (mounted && error == null) _controller?.play();
        }),
      );
      return;
    }
    if (!controller.value.isInitialized) return;
    controller.value.isPlaying ? controller.pause() : controller.play();
    _showControls();
    if (mounted) setState(() {});
  }

  void toggleMute() {
    final controller = _controller;
    if (controller == null) return;
    if (!controller.value.isInitialized) return;
    controller.setVolume(controller.value.volume > 0 ? 0 : 1);
    _showControls();
    if (mounted) setState(() {});
  }

  void _showControls() {
    if (!widget.fullscreen) return;
    if (!_controlsVisible && mounted) {
      setState(() => _controlsVisible = true);
    }
    _scheduleControlsHide();
  }

  void _scheduleControlsHide() {
    if (!widget.fullscreen) return;
    _controlsHideTimer?.cancel();
    _controlsHideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || !_controlsVisible) return;
      setState(() => _controlsVisible = false);
    });
  }

  void handlePreviewTap(TapDownDetails details) {
    if (widget.fullscreen && !_controlsVisible) {
      _showControls();
      return;
    }

    final canOpenFullscreen =
        widget.onTapOutsidePlay != null ||
        widget.onFullscreen != null ||
        widget.onFullscreenAtPosition != null;
    if (!canOpenFullscreen || widget.fullscreen) {
      togglePlay();
      return;
    }
    final size = context.size;
    if (size == null) return;
    final center = Offset(size.width / 2, size.height / 2);
    if ((details.localPosition - center).distance <= 68) {
      togglePlay();
    } else {
      openFullscreen();
    }
  }

  void openFullscreen() {
    final controller = _controller;
    final wasPlaying =
        controller?.value.isInitialized == true && controller!.value.isPlaying;
    final position = controller?.value.isInitialized == true
        ? controller!.value.position
        : Duration.zero;
    controller?.pause();

    final callback = widget.onFullscreenAtPosition;
    if (callback != null) {
      callback(position, wasPlaying);
    } else if (widget.onFullscreen != null) {
      widget.onFullscreen?.call();
    } else {
      widget.onTapOutsidePlay?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: Text(
          error!,
          style: const TextStyle(color: Colors.white),
          textAlign: TextAlign.center,
        ),
      );
    }

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      final isInitializing = _initializeFuture != null;
      return GestureDetector(
        onTap: togglePlay,
        child: ColoredBox(
          color: Colors.black,
          child: Center(
            child: isInitializing
                ? const CircularProgressIndicator(color: Colors.white)
                : Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow,
                      color: Colors.white,
                      size: 38,
                    ),
                  ),
          ),
        ),
      );
    }

    final value = controller.value;
    final position = value.position;
    final duration = value.duration;
    // Some Android codecs briefly report an invalid aspect ratio while the
    // video metadata is settling. Passing NaN to AspectRatio poisons layout
    // coordinates and can freeze the whole screen.
    final reportedAspectRatio = value.aspectRatio;
    final aspectRatio = reportedAspectRatio.isFinite && reportedAspectRatio > 0
        ? reportedAspectRatio
        : 16 / 9;
    final maxMs = duration.inMilliseconds <= 0
        ? 1.0
        : duration.inMilliseconds.toDouble();
    final currentMs = position.inMilliseconds.clamp(0, maxMs.toInt());
    final controlsBottom = widget.fullscreen
        ? MediaQuery.of(context).padding.bottom + 14
        : 0.0;

    return GestureDetector(
      onTapDown: handlePreviewTap,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black,
          boxShadow: widget.fullscreen
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (widget.previewAspectRatio == null)
              Center(
                child: AspectRatio(
                  aspectRatio: aspectRatio,
                  child: VideoPlayer(controller),
                ),
              )
            else
              Positioned.fill(
                child: ClipRect(
                  child: FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: 1000,
                      height: 1000 / aspectRatio,
                      child: VideoPlayer(controller),
                    ),
                  ),
                ),
              ),
            if (!value.isPlaying && (!widget.fullscreen || _controlsVisible))
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow,
                  color: Colors.white,
                  size: 38,
                ),
              ),
            if (widget.fullscreen)
              Positioned(
                left: 0,
                right: 0,
                bottom: controlsBottom,
                child: IgnorePointer(
                  ignoring: !_controlsVisible,
                  child: AnimatedOpacity(
                    opacity: _controlsVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOut,
                    child: Listener(
                      onPointerDown: (_) => _showControls(),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.72),
                            ],
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6,
                                ),
                              ),
                              child: Slider(
                                min: 0,
                                max: maxMs,
                                value: currentMs.toDouble(),
                                onChanged: (next) {
                                  controller.seekTo(
                                    Duration(milliseconds: next.round()),
                                  );
                                  _showControls();
                                },
                              ),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  onPressed: togglePlay,
                                  icon: Icon(
                                    value.isPlaying
                                        ? Icons.pause
                                        : Icons.play_arrow,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  '${formatDuration(position)} / ${formatDuration(duration)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                IconButton(
                                  onPressed: toggleMute,
                                  icon: Icon(
                                    value.volume > 0
                                        ? Icons.volume_up
                                        : Icons.volume_off,
                                    color: Colors.white,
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
              ),
          ],
        ),
      ),
    );
  }
}
