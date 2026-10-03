import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/conversation_model.dart';
import 'call_service.dart';
import 'call_sound_service.dart';
import 'pip_service.dart';
import 'socket_service.dart';

class CallManager extends ChangeNotifier {
  static final CallManager instance = CallManager._();
  CallManager._();

  CallService? service;
  ConversationModel? conversation;

  bool active = false;
  bool minimized = false;
  bool callScreenVisible = false;
  bool isVideo = false;
  bool connected = false;

  bool isMuted = false;
  bool isCameraOff = false;
  bool speakerOn = false;
  bool ending = false;

  int seconds = 0;
  Timer? timer;
  bool socketListenersAttached = false;
  late final Function(dynamic) handleRemoteCallEnded = (data) async {
    if (!active) return;

    final eventSessionId = data is Map
        ? data['callSessionId']?.toString()
        : null;
    final activeSessionId = service?.callSessionId;
    if (eventSessionId != null &&
        activeSessionId != null &&
        eventSessionId != activeSessionId) {
      debugPrint(
        'CALLMANAGER IGNORE STALE END: event=$eventSessionId '
        'active=$activeSessionId',
      );
      return;
    }

    await CallSoundService.instance.playEnded();
    await PipService.setCallActive(active: false, isVideo: false);
    await PipService.stopCallForegroundService();
    await end(notifyRemote: false, reason: 'reset');
  };
  late final Function(dynamic) handleIceRestartOffer = (data) async {
    if (!active || ending || data == null || data['offer'] == null) return;
    await service?.handleIceRestartOffer(
      Map<String, dynamic>.from(data['offer']),
    );
  };
  late final Function(dynamic) handleIceCandidate = (data) async {
    if (!active || ending || data == null || data['candidate'] == null) return;

    final eventSessionId = data is Map
        ? data['callSessionId']?.toString()
        : null;
    final activeSessionId = service?.callSessionId;
    if (eventSessionId != null &&
        activeSessionId != null &&
        eventSessionId != activeSessionId) {
      debugPrint(
        'CALLMANAGER IGNORE STALE ICE: event=$eventSessionId '
        'active=$activeSessionId',
      );
      return;
    }

    await service?.handleIceCandidate(
      Map<String, dynamic>.from(data['candidate']),
    );
  };
  late final Function(dynamic) handleIceRestartAnswer = (data) async {
    if (!active || ending || data == null || data['answer'] == null) return;
    await service?.handleIceRestartAnswer(
      Map<String, dynamic>.from(data['answer']),
    );
  };
  late final Function(dynamic) handleCallAnswerRegistered = (data) {
    if (!active || ending || service?.isCaller != false || data is! Map) return;
    service?.markAnswerRegistered(
      callSessionId: data['callSessionId']?.toString(),
      answerId: data['answerId']?.toString(),
    );
  };
  late final Function(dynamic) handleCallReconnected = (data) async {
    if (!active ||
        ending ||
        service?.isCaller != true ||
        service?.remoteDescriptionSet != true) {
      return;
    }

    final eventSessionId = data is Map
        ? data['callSessionId']?.toString()
        : null;
    final activeSessionId = service?.callSessionId;
    if (eventSessionId != null &&
        activeSessionId != null &&
        eventSessionId != activeSessionId) {
      debugPrint(
        'CALLMANAGER IGNORE STALE RECONNECT: event=$eventSessionId '
        'active=$activeSessionId',
      );
      return;
    }

    debugPrint('CALLMANAGER: active caller socket rejoined, restarting ICE');
    await service?.restartIce();
  };

  String get time {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  final List<Map<String, dynamic>> pendingIncomingIceCandidates = [];

  void addPendingIncomingIceCandidate(Map<String, dynamic> candidate) {
    pendingIncomingIceCandidates.add(candidate);
    debugPrint('GLOBAL ICE SAVED: ${pendingIncomingIceCandidates.length}');
  }

  List<Map<String, dynamic>> takePendingIncomingIceCandidates() {
    final items = List<Map<String, dynamic>>.from(pendingIncomingIceCandidates);
    pendingIncomingIceCandidates.clear();
    return items;
  }

  void attach({
    required CallService callService,
    required ConversationModel callConversation,
    required bool video,
  }) {
    service = callService;
    callService.onReconnectTimeout = () async {
      if (!active || ending) return;
      await CallSoundService.instance.playEnded();
      await PipService.setCallActive(active: false, isVideo: false);
      await PipService.stopCallForegroundService();
      await end(notifyRemote: true, reason: 'WebRTC reconnect timeout');
    };
    conversation = callConversation;
    isVideo = video;
    active = true;
    minimized = false;
    connected = false;
    attachSocketListeners();
    notifyListeners();
  }

  void attachSocketListeners() {
    if (socketListenersAttached) return;

    final socket = SocketService.instance;
    socket.listen('callEnded', handleRemoteCallEnded);
    socket.listen('callRejected', handleRemoteCallEnded);
    socket.listen('iceCandidate', handleIceCandidate);
    socket.listen('iceRestartOffer', handleIceRestartOffer);
    socket.listen('iceRestartAnswer', handleIceRestartAnswer);
    socket.listen('callAnswerRegistered', handleCallAnswerRegistered);
    socket.listen('callReconnected', handleCallReconnected);
    socketListenersAttached = true;
  }

  void detachSocketListeners() {
    if (!socketListenersAttached) return;

    final socket = SocketService.instance;
    socket.unlisten('callEnded', handleRemoteCallEnded);
    socket.unlisten('callRejected', handleRemoteCallEnded);
    socket.unlisten('iceCandidate', handleIceCandidate);
    socket.unlisten('iceRestartOffer', handleIceRestartOffer);
    socket.unlisten('iceRestartAnswer', handleIceRestartAnswer);
    socket.unlisten('callAnswerRegistered', handleCallAnswerRegistered);
    socket.unlisten('callReconnected', handleCallReconnected);
    socketListenersAttached = false;
  }

  void markConnected() {
    connected = true;

    timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      seconds++;
      notifyListeners();
    });

    notifyListeners();
  }

  void setMuted(bool value) {
    isMuted = value;
    service?.toggleMute(value);
    notifyListeners();
  }

  void setCameraOff(bool value) {
    isCameraOff = value;
    service?.toggleCamera(value);
    notifyListeners();
  }

  Future<void> setSpeakerOn(bool value) async {
    speakerOn = value;
    try {
      await Helper.setSpeakerphoneOn(value);
    } catch (e) {
      debugPrint('SET SPEAKER ERROR: $e');
    }
    notifyListeners();
  }

  void minimize() {
    minimized = true;
    notifyListeners();
  }

  void maximize() {
    minimized = false;
    notifyListeners();
  }

  void setCallScreenVisible(bool value) {
    if (callScreenVisible == value) return;
    callScreenVisible = value;
    notifyListeners();
  }

  Future<void> end({
    bool notifyRemote = false,
    String reason = 'local cleanup',
  }) async {
    if (ending) return;
    ending = true;
    await CallSoundService.instance.stopLoop();

    debugPrint(
      'CALLMANAGER END: notifyRemote=$notifyRemote reason=$reason '
      'active=$active connected=$connected minimized=$minimized '
      'visible=$callScreenVisible seconds=$seconds',
    );

    if (notifyRemote) {
      service?.endCall(durationSeconds: seconds);
    }

    try {
      await Helper.setSpeakerphoneOn(false);
    } catch (e) {
      debugPrint('RESET SPEAKER BEFORE DISPOSE ERROR: $e');
    }

    await service?.dispose();

    timer?.cancel();
    timer = null;

    service = null;
    conversation = null;

    active = false;
    minimized = false;
    callScreenVisible = false;
    connected = false;

    isMuted = false;
    isCameraOff = false;
    speakerOn = false;
    detachSocketListeners();
    try {
      await Helper.setSpeakerphoneOn(false);
    } catch (e) {
      debugPrint('RESET SPEAKER ERROR: $e');
    }

    seconds = 0;
    await CallSoundService.instance.resetAudioSession();
    ending = false;

    notifyListeners();
  }
}
