import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'diagnostic_log.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../services/socket_service.dart';

class CallService {
  static const int _videoMaxBitrateKbps = 2500;
  static const int _videoStartBitrateKbps = 1400;

  final socket = SocketService.instance;

  RTCPeerConnection? peer;
  MediaStream? localStream;
  MediaStream? remoteStream;

  final localRenderer = RTCVideoRenderer();
  final remoteRenderer = RTCVideoRenderer();

  int? currentUserId;
  int? targetUserId;
  String? callSessionId;

  bool isVideo = false;
  bool isCaller = false;
  bool disposed = false;
  bool disposing = false;
  bool restartingIce = false;
  RTCSessionDescription? pendingIceRestartOffer;
  String? lastHandledIceRestartOfferSdp;
  RTCSessionDescription? lastIceRestartAnswer;
  Timer? reconnectTimeoutTimer;
  Timer? reconnectRetryTimer;
  Timer? initialConnectionWatchdogTimer;
  Timer? answerRegistrationRetryTimer;
  String? lastHandledInitialAnswerSdp;
  String? localAnswerId;
  RTCSessionDescription? localAnswer;

  bool remoteDescriptionSet = false;
  final List<Map<String, dynamic>> pendingCandidates = [];

  Function()? onRemoteStream;
  Function()? onConnectionReady;
  Function(RTCPeerConnectionState state)? onConnectionStateChanged;
  Function()? onReconnecting;
  Function()? onReconnected;
  Future<void> Function()? onReconnectTimeout;

  final Map<String, dynamic> config = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {
        'urls': [
          'turn:myfreedomchat.org:3478?transport=udp',
          'turn:myfreedomchat.org:3478?transport=tcp',
        ],
        'username': 'freedom',
        'credential': 'FreedomSecret123',
      },
    ],
    'sdpSemantics': 'unified-plan',
  };

  Future<void> initRenderers() async {
    if (disposed) return;

    await localRenderer.initialize();
    await remoteRenderer.initialize();
  }

  Future<void> loadCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    currentUserId = int.tryParse(prefs.getString('userId') ?? '');
  }

  Future<MediaStream> getLocalMedia(bool withVideo) async {
    final mediaConstraints = {
      'audio': true,
      'video': withVideo
          ? {
              'facingMode': 'user',
              'width': {'min': 640, 'ideal': 1280, 'max': 1280},
              'height': {'min': 360, 'ideal': 720, 'max': 720},
              'frameRate': {'min': 20, 'ideal': 30, 'max': 30},
            }
          : false,
    };

    performanceLog('CALLSERVICE: getUserMedia withVideo=$withVideo');
    final stream = await navigator.mediaDevices.getUserMedia(mediaConstraints);

    localStream = stream;

    try {
      localRenderer.srcObject = stream;
    } catch (_) {}

    return stream;
  }

  Future<RTCPeerConnection> createPeer(int targetId) async {
    final createdPeer = await createPeerConnection(config);

    createdPeer.onIceCandidate = (candidate) {
      if (disposed) return;
      if (candidate.candidate == null) return;

      performanceLog('ICE CANDIDATE: ${candidate.candidate}');

      socket.emit('iceCandidate', {
        'to': targetId,
        'from': currentUserId,
        'candidate': candidate.toMap(),
        'callSessionId': callSessionId,
      });
    };

    createdPeer.onIceConnectionState = (state) {
      if (disposed) return;
      performanceLog('ICE CONNECTION STATE: $state');
    };

    createdPeer.onIceGatheringState = (state) {
      if (disposed) return;
      performanceLog('ICE GATHERING STATE: $state');
    };

    createdPeer.onSignalingState = (state) {
      if (disposed) return;
      performanceLog('SIGNALING STATE: $state');
    };

    createdPeer.onTrack = (event) {
      if (disposed) return;

      performanceLog(
        'ON TRACK: kind=${event.track.kind} streams=${event.streams.length}',
      );

      if (event.streams.isNotEmpty) {
        remoteStream = event.streams.first;
        performanceLog(
          'REMOTE STREAM TRACKS: audio=${remoteStream!.getAudioTracks().length} video=${remoteStream!.getVideoTracks().length}',
        );

        try {
          remoteRenderer.srcObject = remoteStream;
        } catch (_) {}

        onRemoteStream?.call();
      }
    };

    createdPeer.onConnectionState = (state) {
      if (disposed) return;

      performanceLog('PEER CONNECTION STATE: $state');
      onConnectionStateChanged?.call(state);

      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        initialConnectionWatchdogTimer?.cancel();
        initialConnectionWatchdogTimer = null;
        reconnectTimeoutTimer?.cancel();
        reconnectTimeoutTimer = null;
        reconnectRetryTimer?.cancel();
        reconnectRetryTimer = null;
        pendingIceRestartOffer = null;
        lastHandledIceRestartOfferSdp = null;
        lastIceRestartAnswer = null;
        onReconnected?.call();
        onConnectionReady?.call();
        if (currentUserId != null && targetUserId != null) {
          socket.emit('callConnected', {
            'to': targetUserId,
            'from': currentUserId,
            'callSessionId': callSessionId,
          });
        }
      } else if (state ==
              RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _beginReconnectWindow();
      }
    };

    peer = createdPeer;
    return createdPeer;
  }

  Future<void> startCall({
    required int targetId,
    required bool withVideo,
  }) async {
    await loadCurrentUser();

    if (currentUserId == null || disposed) return;

    await socket.connect(force: true);
    if (!socket.isConnected) {
      throw StateError('Socket is not connected');
    }

    targetUserId = targetId;
    isVideo = withVideo;
    isCaller = true;
    callSessionId = const Uuid().v4();

    final stream = await getLocalMedia(withVideo);
    final createdPeer = await createPeer(targetId);

    for (final track in stream.getTracks()) {
      await createdPeer.addTrack(track, stream);
    }

    final rawOffer = await createdPeer.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': withVideo,
    });
    final offer = _withAdaptiveVideoBitrate(rawOffer, withVideo);

    await createdPeer.setLocalDescription(offer);

    socket.emit('callUser', {
      'to': targetId,
      'from': currentUserId,
      'offer': offer.toMap(),
      'withVideo': withVideo,
      'callSessionId': callSessionId,
      'signalingVersion': 2,
    });
  }

  Future<void> acceptCall({
    required int from,
    required Map<String, dynamic> offer,
    required bool withVideo,
    String? callSessionId,
  }) async {
    await loadCurrentUser();

    if (disposed) return;

    targetUserId = from;
    isVideo = withVideo;
    isCaller = false;
    this.callSessionId = callSessionId;

    performanceLog(
      'CALLSERVICE: acceptCall getLocalMedia from=$from withVideo=$withVideo',
    );
    final stream = await getLocalMedia(withVideo);
    final createdPeer = await createPeer(from);

    for (final track in stream.getTracks()) {
      await createdPeer.addTrack(track, stream);
    }

    await createdPeer.setRemoteDescription(
      RTCSessionDescription(offer['sdp'], offer['type']),
    );

    remoteDescriptionSet = true;
    await flushPendingCandidates();

    final rawAnswer = await createdPeer.createAnswer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': withVideo,
    });
    final answer = _withAdaptiveVideoBitrate(rawAnswer, withVideo);

    await createdPeer.setLocalDescription(answer);

    localAnswer = answer;
    localAnswerId = const Uuid().v4();
    _startAnswerRegistrationRetries();
  }

  void _startAnswerRegistrationRetries() {
    answerRegistrationRetryTimer?.cancel();
    var attempts = 0;

    Future<void> sendAnswer() async {
      final answer = localAnswer;
      final targetId = targetUserId;
      if (disposed || answer == null || targetId == null) return;

      if (!socket.isConnected) await socket.connect(force: true);
      if (disposed || !socket.isConnected) return;

      attempts += 1;
      socket.emit('answerCall', {
        'to': targetId,
        'from': currentUserId,
        'answer': answer.toMap(),
        'answerId': localAnswerId,
        'callSessionId': callSessionId,
      });
      performanceLog(
        'CALLSERVICE: answerCall sent attempt=$attempts to=$targetId',
      );
    }

    unawaited(sendAnswer());
    answerRegistrationRetryTimer = Timer.periodic(const Duration(seconds: 2), (
      timer,
    ) {
      if (disposed || attempts >= 8) {
        timer.cancel();
        answerRegistrationRetryTimer = null;
        return;
      }
      unawaited(sendAnswer());
    });
  }

  void markAnswerRegistered({String? callSessionId, String? answerId}) {
    if (disposed || isCaller) return;
    if (callSessionId != null &&
        this.callSessionId != null &&
        callSessionId != this.callSessionId) {
      return;
    }
    if (answerId != null &&
        localAnswerId != null &&
        answerId != localAnswerId) {
      return;
    }

    answerRegistrationRetryTimer?.cancel();
    answerRegistrationRetryTimer = null;
    performanceLog('CALLSERVICE: answerCall registered by server');
  }

  RTCSessionDescription _withAdaptiveVideoBitrate(
    RTCSessionDescription description,
    bool withVideo,
  ) {
    final source = description.sdp;
    if (!withVideo || source == null || !source.contains('m=video')) {
      return description;
    }

    final lines = source.split(RegExp(r'\r?\n'));
    final result = <String>[];
    var inVideoSection = false;
    var bandwidthAdded = false;

    for (final line in lines) {
      if (line.startsWith('m=')) {
        inVideoSection = line.startsWith('m=video');
        bandwidthAdded = false;
      }

      result.add(line);

      if (inVideoSection && !bandwidthAdded && line.startsWith('c=')) {
        result.add('b=AS:$_videoMaxBitrateKbps');
        result.add('b=TIAS:${_videoMaxBitrateKbps * 1000}');
        bandwidthAdded = true;
      }

      if (inVideoSection && line.startsWith('a=fmtp:')) {
        final index = result.length - 1;
        final separator = line.contains(' ') ? ';' : ' ';
        result[index] =
            '$line${separator}x-google-start-bitrate=$_videoStartBitrateKbps;'
            'x-google-max-bitrate=$_videoMaxBitrateKbps;'
            'x-google-min-bitrate=150';
      }
    }

    performanceLog(
      'CALLSERVICE: video bitrate start=${_videoStartBitrateKbps}kbps max=${_videoMaxBitrateKbps}kbps',
    );
    return RTCSessionDescription(result.join('\r\n'), description.type);
  }

  Future<bool> handleAnswer(Map<String, dynamic> answer) async {
    if (disposed) return false;

    final answerSdp = answer['sdp']?.toString();
    if (answerSdp == null || answerSdp.isEmpty) {
      throw StateError('Call answer SDP is empty');
    }
    if (answerSdp == lastHandledInitialAnswerSdp) {
      performanceLog('CALLSERVICE: duplicate initial answer ignored');
      return false;
    }

    final currentPeer = peer;
    if (currentPeer == null) {
      throw StateError('Peer connection is not initialized');
    }

    await currentPeer.setRemoteDescription(
      RTCSessionDescription(answer['sdp'], answer['type']),
    );

    lastHandledInitialAnswerSdp = answerSdp;
    remoteDescriptionSet = true;
    await flushPendingCandidates();
    _startInitialConnectionWatchdog();
    return true;
  }

  void _startInitialConnectionWatchdog() {
    if (disposed || !isCaller) return;
    initialConnectionWatchdogTimer?.cancel();
    var attempts = 0;

    initialConnectionWatchdogTimer = Timer.periodic(const Duration(seconds: 4), (
      timer,
    ) async {
      if (disposed || peer == null) {
        timer.cancel();
        initialConnectionWatchdogTimer = null;
        return;
      }

      final state = peer!.connectionState;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        timer.cancel();
        initialConnectionWatchdogTimer = null;
        return;
      }

      attempts += 1;
      performanceLog(
        'CALLSERVICE: initial connection watchdog attempt=$attempts state=$state',
      );
      if (socket.isConnected) await restartIce();

      if (attempts >= 3) {
        timer.cancel();
        initialConnectionWatchdogTimer = null;
      }
    });
  }

  Future<void> restartIce() async {
    if (disposed || restartingIce || !isCaller || !socket.isConnected) return;
    final currentPeer = peer;
    final targetId = targetUserId;
    if (currentPeer == null || targetId == null) return;

    restartingIce = true;
    try {
      final savedOffer = pendingIceRestartOffer;
      if (savedOffer != null) {
        socket.emit('restartIce', {
          'to': targetId,
          'from': currentUserId,
          'offer': savedOffer.toMap(),
          'callSessionId': callSessionId,
        });
        performanceLog('CALLSERVICE: pending ICE restart offer resent');
        return;
      }

      await currentPeer.restartIce();
      final rawOffer = await currentPeer.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': isVideo,
        'iceRestart': true,
      });
      final offer = _withAdaptiveVideoBitrate(rawOffer, isVideo);
      await currentPeer.setLocalDescription(offer);
      pendingIceRestartOffer = offer;
      socket.emit('restartIce', {
        'to': targetId,
        'from': currentUserId,
        'offer': offer.toMap(),
        'callSessionId': callSessionId,
      });
      performanceLog('CALLSERVICE: ICE restart offer sent');
    } catch (error) {
      performanceLog('CALLSERVICE: ICE restart error: $error');
    } finally {
      restartingIce = false;
    }
  }

  void _beginReconnectWindow() {
    if (disposed || reconnectTimeoutTimer != null) return;

    performanceLog(
      'CALLSERVICE: connection lost, starting 15 second grace period',
    );
    onReconnecting?.call();

    Future<void> attemptReconnect() async {
      await socket.connect(force: true);
      if (!disposed &&
          reconnectTimeoutTimer != null &&
          isCaller &&
          socket.isConnected) {
        await restartIce();
      }
    }

    unawaited(attemptReconnect());
    reconnectRetryTimer?.cancel();
    reconnectRetryTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!disposed && reconnectTimeoutTimer != null) {
        unawaited(attemptReconnect());
      }
    });

    reconnectTimeoutTimer = Timer(const Duration(seconds: 15), () async {
      reconnectTimeoutTimer = null;
      reconnectRetryTimer?.cancel();
      reconnectRetryTimer = null;
      if (disposed) return;
      performanceLog('CALLSERVICE: reconnect timeout');
      await onReconnectTimeout?.call();
    });
  }

  Future<void> handleIceRestartOffer(Map<String, dynamic> offer) async {
    if (disposed || peer == null) return;

    try {
      final offerSdp = offer['sdp']?.toString();
      final savedAnswer = lastIceRestartAnswer;
      if (offerSdp != null &&
          offerSdp == lastHandledIceRestartOfferSdp &&
          savedAnswer != null) {
        socket.emit('answerIceRestart', {
          'to': targetUserId,
          'from': currentUserId,
          'answer': savedAnswer.toMap(),
          'callSessionId': callSessionId,
        });
        performanceLog('CALLSERVICE: cached ICE restart answer resent');
        return;
      }

      await peer!.setRemoteDescription(
        RTCSessionDescription(offer['sdp'], offer['type']),
      );
      remoteDescriptionSet = true;
      final rawAnswer = await peer!.createAnswer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': isVideo,
      });
      final answer = _withAdaptiveVideoBitrate(rawAnswer, isVideo);
      await peer!.setLocalDescription(answer);
      lastHandledIceRestartOfferSdp = offerSdp;
      lastIceRestartAnswer = answer;
      socket.emit('answerIceRestart', {
        'to': targetUserId,
        'from': currentUserId,
        'answer': answer.toMap(),
        'callSessionId': callSessionId,
      });
      performanceLog('CALLSERVICE: ICE restart answer sent');
    } catch (error) {
      performanceLog('CALLSERVICE: handle ICE restart offer error: $error');
    }
  }

  Future<void> handleIceRestartAnswer(Map<String, dynamic> answer) async {
    if (disposed || peer == null) return;

    try {
      await peer!.setRemoteDescription(
        RTCSessionDescription(answer['sdp'], answer['type']),
      );
      remoteDescriptionSet = true;
      pendingIceRestartOffer = null;
      await flushPendingCandidates();
      performanceLog('CALLSERVICE: ICE restart answer applied');
    } catch (error) {
      performanceLog('CALLSERVICE: handle ICE restart answer error: $error');
    }
  }

  Future<void> handleIceCandidate(Map<String, dynamic> candidate) async {
    if (disposed) return;

    if (peer == null || !remoteDescriptionSet) {
      performanceLog('ICE CANDIDATE SAVED TO QUEUE');
      pendingCandidates.add(candidate);
      return;
    }

    try {
      await peer!.addCandidate(
        RTCIceCandidate(
          candidate['candidate'],
          candidate['sdpMid'],
          candidate['sdpMLineIndex'],
        ),
      );
      performanceLog('ICE CANDIDATE ADDED');
    } catch (e) {
      performanceLog('ICE CANDIDATE ADD ERROR: $e');
    }
  }

  Future<void> flushPendingCandidates() async {
    if (peer == null || !remoteDescriptionSet) return;

    for (final candidate in pendingCandidates) {
      try {
        await peer!.addCandidate(
          RTCIceCandidate(
            candidate['candidate'],
            candidate['sdpMid'],
            candidate['sdpMLineIndex'],
          ),
        );
      } catch (e) {
        performanceLog('PENDING ICE CANDIDATE ADD ERROR: $e');
      }
    }

    performanceLog(
      'PENDING ICE CANDIDATES FLUSHED: ${pendingCandidates.length}',
    );
    pendingCandidates.clear();
  }

  void toggleMute(bool muted) {
    final tracks = localStream?.getAudioTracks() ?? [];
    if (tracks.isEmpty) return;

    tracks.first.enabled = !muted;
  }

  void toggleCamera(bool cameraOff) {
    final tracks = localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;

    tracks.first.enabled = !cameraOff;
  }

  Future<void> switchCamera() async {
    final tracks = localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;

    await Helper.switchCamera(tracks.first);
  }

  void endCall({int durationSeconds = 0}) {
    if (targetUserId != null) {
      socket.emit('endCall', {
        'to': targetUserId,
        'from': currentUserId,
        'durationSeconds': durationSeconds,
        'withVideo': isVideo,
        'callSessionId': callSessionId,
      });
    }
  }

  Future<void> dispose() async {
    if (disposed || disposing) return;
    disposing = true;
    reconnectTimeoutTimer?.cancel();
    reconnectTimeoutTimer = null;
    reconnectRetryTimer?.cancel();
    reconnectRetryTimer = null;
    initialConnectionWatchdogTimer?.cancel();
    initialConnectionWatchdogTimer = null;
    answerRegistrationRetryTimer?.cancel();
    answerRegistrationRetryTimer = null;
    pendingIceRestartOffer = null;
    lastHandledIceRestartOfferSdp = null;
    lastIceRestartAnswer = null;
    lastHandledInitialAnswerSdp = null;
    localAnswer = null;
    localAnswerId = null;

    try {
      localRenderer.srcObject = null;
    } catch (_) {}

    try {
      remoteRenderer.srcObject = null;
    } catch (_) {}

    final localTracks = List<MediaStreamTrack>.from(
      localStream?.getTracks() ?? const <MediaStreamTrack>[],
    );
    for (final track in localTracks) {
      try {
        track.enabled = false;
      } catch (_) {}
      try {
        await track.stop();
      } catch (_) {}
    }

    final remoteTracks = List<MediaStreamTrack>.from(
      remoteStream?.getTracks() ?? const <MediaStreamTrack>[],
    );
    for (final track in remoteTracks) {
      try {
        track.enabled = false;
      } catch (_) {}
      try {
        await track.stop();
      } catch (_) {}
    }

    try {
      await localStream?.dispose();
    } catch (_) {}

    try {
      await remoteStream?.dispose();
    } catch (_) {}

    try {
      await peer?.close();
    } catch (_) {}

    peer = null;
    localStream = null;
    remoteStream = null;
    pendingCandidates.clear();
    remoteDescriptionSet = false;

    try {
      await localRenderer.dispose();
    } catch (_) {}

    try {
      await remoteRenderer.dispose();
    } catch (_) {}

    disposed = true;
    disposing = false;
  }
}
