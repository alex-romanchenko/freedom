import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:proximity_screen_lock/proximity_screen_lock.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/conversation_model.dart';
import '../services/call_manager.dart';
import '../services/call_service.dart';
import '../services/call_sound_service.dart';
import '../services/socket_service.dart';
import '../services/pip_service.dart';
import '../services/push_service.dart';
import '../utils/identity_colors.dart';
import '../widgets/cached_media.dart';

class CallScreen extends StatefulWidget {
  final ConversationModel conversation;
  final bool isVideo;
  final Map<String, dynamic>? incomingCallData;

  const CallScreen({
    super.key,
    required this.conversation,
    required this.isVideo,
    this.incomingCallData,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final socket = SocketService.instance;
  final callManager = CallManager.instance;

  late CallService callService;

  Timer? controlsTimer;
  Timer? callTimer;
  Timer? outgoingTimeoutTimer;
  Timer? localVideoExpandTimer;

  bool loadingCall = true;
  bool isMuted = false;
  bool isCameraOff = false;
  bool speakerOn = false;
  bool hasRemoteStream = false;
  bool controlsVisible = true;
  bool isMinimizing = false;
  bool isEndingCall = false;
  bool foregroundServiceStarted = false;
  Future<void>? foregroundServiceStartFuture;
  bool localVideoExpanded = false;
  bool localVideoIsPrimary = false;
  bool managerEndHandled = false;
  bool managerHasBeenActive = false;

  String callStatus = 'Connecting...';
  int callSeconds = 0;

  final ValueNotifier<Offset?> localVideoOffsetNotifier = ValueNotifier(null);

  late final Function(dynamic) handleCallAnswered;
  late final Function(dynamic) handleCallRegistered;
  late final Function(dynamic) handleCallReconnecting;
  late final Function(dynamic) handleCallReconnected;

  @override
  void initState() {
    super.initState();
    callManager.setCallScreenVisible(true);
    managerHasBeenActive = callManager.active;
    callManager.addListener(handleCallManagerChanged);
    if (widget.incomingCallData != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        PipService.dismissCallHandoff();
      });
    }

    final hasActiveCall =
        callManager.active &&
        callManager.service != null &&
        callManager.conversation?.userId == widget.conversation.userId &&
        callManager.isVideo == widget.isVideo;

    if (hasActiveCall) {
      callService = callManager.service!;
      hasRemoteStream = callService.remoteStream != null;
      loadingCall = false;
      callStatus = callManager.connected ? 'Connected' : 'Connecting...';
      callSeconds = callManager.seconds;

      if (callManager.connected) {
        startCallTimer();
        unawaited(startForegroundServiceIfNeeded());
      }
    } else {
      callService = CallService();
      callStatus = 'Connecting...';

      setupProximity();
      initCall();
    }

    isMuted = callManager.isMuted;
    isCameraOff = callManager.isCameraOff;
    speakerOn = callManager.speakerOn;

    callService.onRemoteStream = () {
      if (!mounted) return;

      setState(() {
        hasRemoteStream = true;
        loadingCall = false;
        callStatus = 'Connected';
      });

      callManager.markConnected();
      CallSoundService.instance.stopLoop();
      unawaited(PipService.setCallRinging(false));
      unawaited(startForegroundServiceIfNeeded());
      unawaited(enforceCallAudioRoute(reason: 'remote stream'));
      stopOutgoingTimeout();
      startCallTimer();
    };

    callService.onConnectionReady = () {
      if (!mounted) return;

      setState(() {
        loadingCall = false;
        callStatus = 'Connected';
      });

      callManager.markConnected();
      CallSoundService.instance.stopLoop();
      unawaited(PipService.setCallRinging(false));
      unawaited(startForegroundServiceIfNeeded());
      unawaited(enforceCallAudioRoute(reason: 'connection ready'));
      stopOutgoingTimeout();
      startCallTimer();
    };

    callService.onReconnecting = () {
      if (!mounted || isEndingCall) return;
      setState(() {
        callStatus = 'Reconnecting...';
        loadingCall = false;
      });
      unawaited(CallSoundService.instance.playConnecting());
    };

    callService.onReconnected = () {
      if (!mounted || isEndingCall) return;
      setState(() {
        callStatus = 'Connected';
        loadingCall = false;
      });
      unawaited(CallSoundService.instance.stopLoop());
    };

    listenSocketEvents();
    startOutgoingTimeoutIfNeeded();
    showControls();
  }

  void startOutgoingTimeoutIfNeeded() {
    if (widget.incomingCallData != null || callManager.connected) return;

    outgoingTimeoutTimer?.cancel();
    outgoingTimeoutTimer = Timer(const Duration(seconds: 30), () async {
      if (!mounted || callManager.connected) return;

      setState(() {
        callStatus = 'No answer';
        loadingCall = false;
      });

      await endCall(reason: 'outgoing no-answer timeout');
    });
  }

  void stopOutgoingTimeout() {
    outgoingTimeoutTimer?.cancel();
    outgoingTimeoutTimer = null;
  }

  Future<void> enforceCallAudioRoute({String reason = ''}) async {
    try {
      final useSpeaker = widget.isVideo;
      debugPrint('CALLSCREEN AUDIO ROUTE: speaker=$useSpeaker reason=$reason');
      await callManager.setSpeakerOn(useSpeaker);

      if (!mounted) return;

      setState(() {
        speakerOn = useSpeaker;
      });
    } catch (e) {
      debugPrint('CALLSCREEN AUDIO ROUTE ERROR: $e');
    }
  }

  Future<void> initCall() async {
    try {
      await callService.initRenderers();

      callManager.attach(
        callService: callService,
        callConversation: widget.conversation,
        video: widget.isVideo,
      );

      await PipService.setCallActive(active: true, isVideo: widget.isVideo);
      await startForegroundServiceIfNeeded();

      if (widget.incomingCallData != null) {
        // Remove CallKit only after MainActivity is configured over keyguard.
        await FlutterCallkitIncoming.endAllCalls();
      }

      await enforceCallAudioRoute(reason: 'before media');

      if (widget.incomingCallData == null) {
        await PipService.setCallRinging(true);
        unawaited(CallSoundService.instance.playConnecting());
      } else {
        unawaited(CallSoundService.instance.playConnecting());
      }

      if (widget.incomingCallData != null) {
        final from = int.tryParse('${widget.incomingCallData!['from']}');

        if (from == null) {
          throw Exception('Caller id is empty');
        }

        final offer = Map<String, dynamic>.from(
          widget.incomingCallData!['offer'],
        );

        debugPrint(
          'CALLSCREEN INIT: acceptCall from=$from withVideo=${widget.isVideo}',
        );
        await callService.acceptCall(
          from: from,
          offer: offer,
          withVideo: widget.isVideo,
          callSessionId: widget.incomingCallData!['callSessionId']?.toString(),
        );
        await enforceCallAudioRoute(reason: 'after acceptCall');
        unawaited(
          Future.delayed(const Duration(milliseconds: 600), () {
            return enforceCallAudioRoute(reason: 'delayed after acceptCall');
          }),
        );
        final savedCandidates =
            widget.incomingCallData!['iceCandidates'] is List
            ? (widget.incomingCallData!['iceCandidates'] as List)
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList()
            : <Map<String, dynamic>>[];
        final pendingCandidates = callManager
            .takePendingIncomingIceCandidates();
        PushService.stopPendingCallIceListener();

        final uniqueCandidates = <String, Map<String, dynamic>>{};
        for (final candidate in [...savedCandidates, ...pendingCandidates]) {
          final key =
              '${candidate['candidate']}:${candidate['sdpMid']}:${candidate['sdpMLineIndex']}';
          uniqueCandidates[key] = candidate;
        }

        for (final candidate in uniqueCandidates.values) {
          await callService.handleIceCandidate(candidate);
        }

        debugPrint(
          'PENDING ICE FLUSHED TO CALL SERVICE: saved=${savedCandidates.length} buffered=${pendingCandidates.length} unique=${uniqueCandidates.length}',
        );
      } else {
        final targetId = widget.conversation.userId;

        if (targetId == null) {
          throw Exception('User id is empty');
        }

        await callService.startCall(
          targetId: targetId,
          withVideo: widget.isVideo,
        );
        await enforceCallAudioRoute(reason: 'after startCall');
      }
    } catch (e) {
      debugPrint('INIT CALL ERROR: $e');

      if (!mounted) return;

      setState(() {
        callStatus = 'Connection error';
      });
    }

    if (!mounted) return;

    setState(() {
      loadingCall = false;
    });
  }

  Future<void> startForegroundServiceIfNeeded() async {
    if (foregroundServiceStarted) return;
    final existingStart = foregroundServiceStartFuture;
    if (existingStart != null) return existingStart;

    final startFuture = _startForegroundServiceWithRetry();
    foregroundServiceStartFuture = startFuture;
    try {
      await startFuture;
    } finally {
      if (identical(foregroundServiceStartFuture, startFuture)) {
        foregroundServiceStartFuture = null;
      }
    }
  }

  Future<void> _startForegroundServiceWithRetry() async {
    for (var attempt = 1; attempt <= 3; attempt++) {
      if (isEndingCall || !callManager.active) return;

      debugPrint(
        'CALLSCREEN: starting call foreground service attempt=$attempt',
      );
      final started = await PipService.startCallForegroundService(
        callerId: widget.conversation.userId?.toString(),
        callerName: widget.conversation.displayName,
        callerAvatar: ApiConfig.fileUrl(widget.conversation.avatar),
        isVideo: widget.isVideo,
      );
      if (started) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      final running = started
          ? await PipService.isCallForegroundServiceRunning()
          : false;
      if (running) {
        foregroundServiceStarted = true;
        debugPrint('CALLSCREEN: call foreground service started');
        return;
      }

      if (attempt < 3) {
        await Future<void>.delayed(Duration(milliseconds: 350 * attempt));
      }
    }

    debugPrint('CALLSCREEN: call foreground service failed after 3 attempts');
  }

  void minimizeCall() {
    PipService.isInPip = false;

    isMinimizing = true;
    callManager.minimize();

    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  void startCallTimer() {
    if (callTimer != null) return;

    callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;

      setState(() {
        callSeconds++;
      });
    });
  }

  String get formattedCallTime {
    final minutes = (callSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (callSeconds % 60).toString().padLeft(2, '0');

    return '$minutes:$seconds';
  }

  String get statusLine {
    if (callStatus == 'Connected') {
      return formattedCallTime;
    }

    return switch (callStatus) {
      'Connecting...' => context.tr('call_connecting'),
      'Ringing...' => context.tr('call_ringing'),
      'Reconnecting...' => context.tr('call_reconnecting'),
      'Call rejected' => context.tr('call_rejected'),
      'No answer' => context.tr('call_no_answer'),
      'Connection error' => context.tr('call_connection_error'),
      _ => callStatus,
    };
  }

  void showControls() {
    if (!mounted) return;

    controlsTimer?.cancel();

    if (!controlsVisible) {
      setState(() {
        controlsVisible = true;
      });
    }

    if (!widget.isVideo) return;

    controlsTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;

      setState(() {
        controlsVisible = false;
      });
    });
  }

  void toggleControls() {
    if (!widget.isVideo) {
      showControls();
      return;
    }

    if (widget.isVideo && localVideoExpanded) {
      collapseLocalVideoPreview();
      showControls();
      return;
    }

    if (controlsVisible) {
      controlsTimer?.cancel();

      setState(() {
        controlsVisible = false;
      });

      return;
    }

    showControls();
  }

  void collapseLocalVideoPreview() {
    localVideoExpandTimer?.cancel();

    if (!mounted || !localVideoExpanded) return;

    setState(() {
      localVideoExpanded = false;
    });
  }

  void expandLocalVideoPreview() {
    showControls();

    setState(() {
      localVideoExpanded = true;
    });

    localVideoExpandTimer?.cancel();
    localVideoExpandTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;

      setState(() {
        localVideoExpanded = false;
      });
    });
  }

  void toggleLocalVideoPreviewSize() {
    if (localVideoExpanded) {
      collapseLocalVideoPreview();
      showControls();
      return;
    }

    expandLocalVideoPreview();
  }

  void swapVideoRenderers() {
    showControls();
    localVideoExpandTimer?.cancel();

    setState(() {
      localVideoIsPrimary = !localVideoIsPrimary;
      localVideoExpanded = false;
    });
  }

  void listenSocketEvents() {
    handleCallRegistered = (_) async {
      if (!mounted || widget.incomingCallData != null || isEndingCall) return;
      setState(() {
        callStatus = 'Ringing...';
      });
      await CallSoundService.instance.playOutgoingRing();
    };

    handleCallAnswered = (data) async {
      if (data == null || data['answer'] == null) return;

      final eventSessionId = data['callSessionId']?.toString();
      final activeSessionId = callService.callSessionId;
      if (eventSessionId != null &&
          eventSessionId.isNotEmpty &&
          activeSessionId != null &&
          activeSessionId.isNotEmpty &&
          eventSessionId != activeSessionId) {
        debugPrint(
          'CALLSCREEN IGNORE STALE ANSWER: event=$eventSessionId active=$activeSessionId',
        );
        return;
      }

      final answer = Map<String, dynamic>.from(data['answer']);
      try {
        final applied = await callService.handleAnswer(answer);
        socket.emit('callAnswerReceived', {
          'to': callService.targetUserId,
          'from': callService.currentUserId,
          'callSessionId': callService.callSessionId,
        });

        if (!applied) return;
      } catch (error) {
        debugPrint('CALLSCREEN ANSWER APPLY ERROR: $error');
        return;
      }

      if (!mounted) return;

      setState(() {
        callStatus = 'Connecting...';
      });
      await CallSoundService.instance.playConnecting();
    };

    handleCallReconnecting = (_) async {
      if (!mounted || isEndingCall) return;

      setState(() {
        callStatus = 'Reconnecting...';
        loadingCall = false;
      });

      await CallSoundService.instance.playConnecting();
    };

    handleCallReconnected = (_) async {
      if (!mounted || isEndingCall) return;

      setState(() {
        callStatus = 'Reconnecting...';
        loadingCall = false;
      });
      // Keep the existing reconnect tone running. Starting it again here can
      // race with WebRTC's connected callback and make it play indefinitely.
    };

    socket.listen('callRegistered', handleCallRegistered);
    socket.listen('callAnswered', handleCallAnswered);
    socket.listen('callReconnecting', handleCallReconnecting);
    socket.listen('callReconnected', handleCallReconnected);
  }

  Future<void> setupProximity() async {
    if (widget.isVideo) return;

    try {
      await ProximityScreenLock.setActive(true);
    } catch (e) {
      debugPrint('PROXIMITY START ERROR: $e');
    }
  }

  Future<void> stopProximity() async {
    try {
      await ProximityScreenLock.setActive(false);
    } catch (e) {
      debugPrint('PROXIMITY STOP ERROR: $e');
    }
  }

  void handleCallManagerChanged() {
    if (!mounted || isEndingCall || managerEndHandled) {
      return;
    }

    if (callManager.active) {
      managerHasBeenActive = true;
      return;
    }

    if (!managerHasBeenActive) {
      return;
    }

    managerEndHandled = true;
    stopOutgoingTimeout();
    unawaited(closeAfterManagerEnded());
  }

  Future<void> closeAfterManagerEnded() async {
    await CallSoundService.instance.stopLoop();
    await PushService.clearAcceptedCallMarker();
    await stopProximity();
    foregroundServiceStarted = false;

    if (!mounted) return;

    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    callManager.removeListener(handleCallManagerChanged);
    callManager.setCallScreenVisible(false);
    controlsTimer?.cancel();
    callTimer?.cancel();
    outgoingTimeoutTimer?.cancel();
    localVideoExpandTimer?.cancel();

    socket.unlisten('callRegistered', handleCallRegistered);
    socket.unlisten('callAnswered', handleCallAnswered);
    socket.unlisten('callReconnecting', handleCallReconnecting);
    socket.unlisten('callReconnected', handleCallReconnected);
    localVideoOffsetNotifier.dispose();
    if (!isMinimizing && callManager.active && !callManager.minimized) {
      callManager.minimize();
      unawaited(
        PipService.setCallActive(active: true, isVideo: callManager.isVideo),
      );
    }

    if (!isMinimizing && !callManager.active) {
      unawaited(stopProximity());
    }

    super.dispose();
  }

  String get title {
    return widget.conversation.displayName ??
        widget.conversation.username ??
        'User';
  }

  String get avatarUrl {
    return ApiConfig.fileUrl(widget.conversation.avatar);
  }

  Future<void> endCall({String reason = 'user hangup'}) async {
    if (isEndingCall) return;
    isEndingCall = true;

    debugPrint('CALLSCREEN END CALL: reason=$reason');
    await CallSoundService.instance.playEnded();
    await PipService.setCallActive(active: false, isVideo: false);
    await PipService.stopCallForegroundService();
    foregroundServiceStarted = false;
    await callManager.end(notifyRemote: true, reason: reason);
    await PushService.clearAcceptedCallMarker();
    await stopProximity();

    if (!mounted) return;

    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  Widget buildAvatar() {
    if (avatarUrl.isNotEmpty) {
      return CircleAvatar(
        radius: 58,
        backgroundColor: IdentityColors.avatarBackground(
          widget.conversation.username ??
              widget.conversation.userId?.toString() ??
              title,
        ),
        backgroundImage: cachedImageProvider(avatarUrl, cacheSize: 384),
      );
    }

    return CircleAvatar(
      radius: 58,
      backgroundColor: IdentityColors.avatarBackground(
        widget.conversation.username ??
            widget.conversation.userId?.toString() ??
            title,
      ),
      foregroundColor: IdentityColors.avatarForeground,
      child: Text(
        title.isNotEmpty ? title[0].toUpperCase() : '?',
        style: const TextStyle(
          color: IdentityColors.avatarForeground,
          fontSize: 42,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget roundButton({
    required IconData icon,
    required VoidCallback onTap,
    Color background = const Color(0xff1f2937),
    Color color = Colors.white,
  }) {
    return GestureDetector(
      onTap: () {
        showControls();
        onTap();
      },
      child: Container(
        width: 62,
        height: 62,
        decoration: BoxDecoration(color: background, shape: BoxShape.circle),
        child: Icon(icon, color: color, size: 29),
      ),
    );
  }

  Widget minimizeTopButton() {
    return Positioned(
      top: 18,
      left: 12,
      child: AnimatedOpacity(
        opacity: controlsVisible ? 1 : 0,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
        child: IgnorePointer(
          ignoring: !controlsVisible,
          child: IconButton(
            onPressed: minimizeCall,
            icon: Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.picture_in_picture_alt,
                color: Colors.white,
                size: 26,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget audioCallBody() {
    final isConnected = callStatus == 'Connected' || callManager.connected;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 850),
      curve: Curves.easeOutCubic,
      color: isConnected ? const Color(0xFF16B86A) : const Color(0xff07172f),
      child: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: toggleControls,
          child: Stack(
            children: [
              Column(
                children: [
                  const Spacer(),
                  buildAvatar(),
                  const SizedBox(height: 24),
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    statusLine,
                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  const Spacer(),
                  AnimatedOpacity(
                    opacity: controlsVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.easeOut,
                    child: IgnorePointer(
                      ignoring: !controlsVisible,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          roundButton(
                            icon: isMuted ? Icons.mic_off : Icons.mic,
                            onTap: () {
                              setState(() {
                                isMuted = !isMuted;
                              });

                              callManager.setMuted(isMuted);
                            },
                          ),
                          const SizedBox(width: 28),
                          roundButton(
                            icon: Icons.call_end,
                            background: Colors.red,
                            onTap: endCall,
                          ),
                          const SizedBox(width: 28),
                          roundButton(
                            icon: speakerOn
                                ? Icons.volume_up
                                : Icons.volume_down,
                            onTap: () async {
                              setState(() {
                                speakerOn = !speakerOn;
                              });

                              await callManager.setSpeakerOn(speakerOn);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 42),
                ],
              ),
              minimizeTopButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget videoCallBody(Size size) {
    debugPrint('CALL SCREEN SIZE: ${size.width} x ${size.height}');
    final isPipLike = PipService.isInPip;
    if (isPipLike) {
      return Container(
        color: Colors.black,
        child: RTCVideoView(
          callService.remoteRenderer,
          mirror: false,
          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        ),
      );
    }

    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    final localWidth = localVideoExpanded
        ? (isLandscape ? 270.0 : 186.0)
        : (isLandscape ? 170.0 : 118.0);
    final localHeight = localVideoExpanded
        ? (isLandscape ? 186.0 : 270.0)
        : (isLandscape ? 118.0 : 170.0);
    final primaryRenderer = localVideoIsPrimary
        ? callService.localRenderer
        : callService.remoteRenderer;
    final previewRenderer = localVideoIsPrimary
        ? callService.remoteRenderer
        : callService.localRenderer;
    final primaryIsLocal = localVideoIsPrimary;
    final previewIsLocal = !localVideoIsPrimary;
    final shouldShowPreview =
        !isPipLike && (!isCameraOff || localVideoIsPrimary);
    final isConnected = callStatus == 'Connected' || callManager.connected;

    final defaultOffset = Offset(
      size.width - localWidth - 18,
      isLandscape ? 34 : 64,
    );

    final rawMaxX = size.width - localWidth - 8;
    final rawMaxY = size.height - localHeight - 110;

    final maxX = rawMaxX < 8.0 ? 8.0 : rawMaxX;
    final maxY = rawMaxY < 8.0 ? 8.0 : rawMaxY;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: toggleControls,
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              color: Colors.black,
              child: loadingCall && !hasRemoteStream && !isConnected
                  ? const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    )
                  : RTCVideoView(
                      primaryRenderer,
                      mirror: primaryIsLocal,
                      objectFit:
                          RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                    ),
            ),
          ),

          minimizeTopButton(),

          AnimatedOpacity(
            opacity: !hasRemoteStream && !isConnected && controlsVisible
                ? 1
                : 0,
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOut,
            child: IgnorePointer(
              ignoring: hasRemoteStream || isConnected || !controlsVisible,
              child: Padding(
                padding: const EdgeInsets.only(top: 46, left: 20, right: 20),
                child: Row(
                  children: [
                    buildAvatar(),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            statusLine,
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          if (isConnected && controlsVisible)
            Positioned(
              top: 38,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    statusLine,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),

          if (shouldShowPreview)
            ValueListenableBuilder<Offset?>(
              valueListenable: localVideoOffsetNotifier,
              builder: (context, localVideoOffset, child) {
                final currentOffset = localVideoOffset ?? defaultOffset;
                final safeOffset = Offset(
                  currentOffset.dx.clamp(8.0, maxX),
                  currentOffset.dy.clamp(8.0, maxY),
                );

                return AnimatedPositioned(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  left: safeOffset.dx,
                  top: safeOffset.dy,
                  child: GestureDetector(
                    onTap: toggleLocalVideoPreviewSize,
                    onPanUpdate: (details) {
                      final nextOffset = safeOffset + details.delta * 2.0;

                      localVideoOffsetNotifier.value = Offset(
                        nextOffset.dx.clamp(8.0, maxX),
                        nextOffset.dy.clamp(8.0, maxY),
                      );
                    },
                    child: child,
                  ),
                );
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: localWidth,
                height: localHeight,
                decoration: BoxDecoration(
                  color: const Color(0xff111827),
                  borderRadius: BorderRadius.circular(
                    localVideoExpanded ? 22 : 18,
                  ),
                  border: Border.all(color: Colors.white24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    localVideoExpanded ? 22 : 18,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      localVideoIsPrimary && !hasRemoteStream
                          ? const Center(
                              child: CircularProgressIndicator(
                                color: Colors.white,
                              ),
                            )
                          : RTCVideoView(
                              previewRenderer,
                              mirror: previewIsLocal,
                              objectFit: RTCVideoViewObjectFit
                                  .RTCVideoViewObjectFitCover,
                            ),
                      Positioned(
                        top: 7,
                        right: 7,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: swapVideoRenderers,
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.42),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.22),
                              ),
                            ),
                            child: const Icon(
                              Icons.swap_vert,
                              color: Colors.white,
                              size: 21,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (!isPipLike)
            Positioned(
              left: 0,
              right: 0,
              bottom: isLandscape ? 24 : 34,
              child: AnimatedOpacity(
                opacity: controlsVisible ? 1 : 0,
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOut,
                child: IgnorePointer(
                  ignoring: !controlsVisible,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      roundButton(
                        icon: isMuted ? Icons.mic_off : Icons.mic,
                        onTap: () {
                          setState(() {
                            isMuted = !isMuted;
                          });

                          callManager.setMuted(isMuted);
                        },
                      ),
                      const SizedBox(width: 16),
                      roundButton(
                        icon: isCameraOff ? Icons.videocam_off : Icons.videocam,
                        onTap: () {
                          setState(() {
                            isCameraOff = !isCameraOff;
                          });

                          callManager.setCameraOff(isCameraOff);
                        },
                      ),
                      const SizedBox(width: 16),
                      roundButton(
                        icon: Icons.cameraswitch,
                        onTap: () async {
                          await callService.switchCamera();
                        },
                      ),
                      const SizedBox(width: 16),
                      roundButton(
                        icon: Icons.call_end,
                        background: Colors.red,
                        onTap: endCall,
                      ),
                    ],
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
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;

        minimizeCall();
      },
      child: Scaffold(
        backgroundColor: widget.isVideo
            ? Colors.black
            : const Color(0xff07172f),
        body: widget.isVideo
            ? SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) => videoCallBody(
                    Size(constraints.maxWidth, constraints.maxHeight),
                  ),
                ),
              )
            : audioCallBody(),
      ),
    );
  }
}
