import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/conversation_model.dart';
import '../services/call_manager.dart';
import '../services/call_sound_service.dart';
import '../services/pip_service.dart';
import '../services/push_service.dart';
import '../services/socket_service.dart';
import '../utils/identity_colors.dart';
import '../widgets/cached_media.dart';
import 'call_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class IncomingCallScreen extends StatefulWidget {
  final Map<String, dynamic> callData;

  const IncomingCallScreen({super.key, required this.callData});

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen> {
  final socket = SocketService.instance;
  final callManager = CallManager.instance;
  Timer? incomingTimeoutTimer;
  late final Function(dynamic) handleIceCandidate;
  late final Function(dynamic) handleCallHandledOnOtherDevice;
  late final Function(dynamic) handleCallAnsweredOnOtherDevice;
  late final Function(dynamic) handleCallEnded;
  late final Function(dynamic) handleCallRejected;

  @override
  void initState() {
    super.initState();

    debugPrint('INCOMING CALL SCREEN OPENED: from=${widget.callData['from']}');
    CallSoundService.instance.playIncomingCall();

    handleIceCandidate = (data) {
      if (data == null || data['candidate'] == null) return;

      final candidate = Map<String, dynamic>.from(data['candidate']);
      callManager.addPendingIncomingIceCandidate(candidate);
    };

    handleCallHandledOnOtherDevice = (_) {
      closeIncomingCall();
    };

    handleCallAnsweredOnOtherDevice = (data) {
      final eventSessionId = data is Map
          ? data['callSessionId']?.toString()
          : null;
      final currentSessionId = widget.callData['callSessionId']?.toString();
      if (eventSessionId != null &&
          eventSessionId.isNotEmpty &&
          currentSessionId != null &&
          currentSessionId.isNotEmpty &&
          eventSessionId != currentSessionId) {
        return;
      }
      closeIncomingCall();
    };

    handleCallEnded = (_) async {
      await closeIncomingCall();
    };

    handleCallRejected = (_) async {
      await closeIncomingCall();
    };

    socket.listen('iceCandidate', handleIceCandidate);
    socket.listen('callHandledOnOtherDevice', handleCallHandledOnOtherDevice);
    socket.listen('callAnsweredOnOtherDevice', handleCallAnsweredOnOtherDevice);
    socket.listen('callEnded', handleCallEnded);
    socket.listen('callRejected', handleCallRejected);

    incomingTimeoutTimer = Timer(const Duration(seconds: 30), () async {
      await closeIncomingCall();
    });
  }

  Future<void> closeIncomingCall() async {
    incomingTimeoutTimer?.cancel();
    await CallSoundService.instance.stopAll();
    callManager.takePendingIncomingIceCandidates();
    await PipService.setCallActive(active: false, isVideo: false);
    await PipService.stopCallForegroundService();
    await FlutterCallkitIncoming.endAllCalls();

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(false);
  }

  @override
  void dispose() {
    incomingTimeoutTimer?.cancel();
    unawaited(CallSoundService.instance.stopAll());
    socket.unlisten('iceCandidate', handleIceCandidate);
    socket.unlisten('callHandledOnOtherDevice', handleCallHandledOnOtherDevice);
    socket.unlisten(
      'callAnsweredOnOtherDevice',
      handleCallAnsweredOnOtherDevice,
    );
    socket.unlisten('callEnded', handleCallEnded);
    socket.unlisten('callRejected', handleCallRejected);
    super.dispose();
  }

  String get callerName {
    final caller = widget.callData['caller'];

    if (caller is Map) {
      return caller['display_name'] ??
          caller['username'] ??
          'User ${widget.callData['from']}';
    }

    return 'User ${widget.callData['from']}';
  }

  String get callerAvatar {
    final caller = widget.callData['caller'];

    if (caller is Map) {
      return ApiConfig.fileUrl(caller['avatar']);
    }

    return '';
  }

  String get callerIdentity {
    final caller = widget.callData['caller'];
    if (caller is Map) {
      final username = caller['username']?.toString() ?? '';
      if (username.isNotEmpty) return username;
      final id = caller['id']?.toString() ?? '';
      if (id.isNotEmpty) return id;
    }
    return widget.callData['from']?.toString() ?? callerName;
  }

  bool get isVideo {
    return widget.callData['withVideo'] == true;
  }

  void reject(BuildContext context) async {
    final callerId = widget.callData['from'];
    final callerIdString = callerId?.toString();

    final prefs = await SharedPreferences.getInstance();
    final currentUserId = prefs.getString('userId');

    if (callerIdString != null && callerIdString.isNotEmpty) {
      await PushService.markRejectedCall(callerIdString);
    }

    await SocketService.instance.connect(force: true);

    SocketService.instance.emit('rejectCall', {
      'to': callerId,
      'from': currentUserId,
      'callSessionId': widget.callData['callSessionId'],
    });

    callManager.takePendingIncomingIceCandidates();
    await CallSoundService.instance.playEnded();
    if (callManager.active) {
      await callManager.end(
        notifyRemote: false,
        reason: 'incoming screen reject after rejectCall emit',
      );
    }
    await PipService.setCallActive(active: false, isVideo: false);
    await PipService.stopCallForegroundService();
    await FlutterCallkitIncoming.endAllCalls();

    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop(false);
  }

  void accept(BuildContext context) async {
    await CallSoundService.instance.stopAll();

    final callData = await loadPendingCallData();
    if (!context.mounted) return;

    final caller = widget.callData['caller'];

    final conversation = ConversationModel(
      id: 0,
      userId: int.tryParse('${widget.callData['from']}'),
      displayName: callerName,
      username: caller is Map ? caller['username'] : null,
      avatar: caller is Map ? caller['avatar'] : null,
      lastMessageText: null,
      unreadCount: 0,
      type: null,
    );

    Navigator.of(context, rootNavigator: true).pushReplacement(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CallScreen(
          conversation: conversation,
          isVideo: isVideo,
          incomingCallData: callData,
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> loadPendingCallData() async {
    final callerId = widget.callData['from']?.toString();
    if (callerId == null || callerId.isEmpty) return widget.callData;

    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      if (token == null || token.isEmpty) return widget.callData;

      final response = await http.get(
        Uri.parse(ApiConfig.api('/pending-call/$callerId')),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode != 200) return widget.callData;

      final payload = Map<String, dynamic>.from(jsonDecode(response.body));
      final updated = Map<String, dynamic>.from(widget.callData);
      final candidates = payload['iceCandidates'];

      if (payload['offer'] is Map) {
        updated['offer'] = Map<String, dynamic>.from(payload['offer']);
      }
      if (payload['withVideo'] is bool) {
        updated['withVideo'] = payload['withVideo'];
      }
      if (candidates is List) {
        updated['iceCandidates'] = candidates
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
      }

      debugPrint(
        'INCOMING CALL ICE RESTORED: ${(updated['iceCandidates'] as List?)?.length ?? 0}',
      );
      return updated;
    } catch (error) {
      debugPrint('INCOMING CALL ICE RESTORE ERROR: $error');
      return widget.callData;
    }
  }

  Widget avatar() {
    if (callerAvatar.isNotEmpty) {
      return CircleAvatar(
        radius: 62,
        backgroundColor: IdentityColors.avatarBackground(callerIdentity),
        backgroundImage: cachedImageProvider(callerAvatar, cacheSize: 384),
      );
    }

    return CircleAvatar(
      radius: 62,
      backgroundColor: IdentityColors.avatarBackground(callerIdentity),
      foregroundColor: IdentityColors.avatarForeground,
      child: Text(
        callerName.isNotEmpty ? callerName[0].toUpperCase() : '?',
        style: const TextStyle(
          color: IdentityColors.avatarForeground,
          fontSize: 44,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget button({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 74,
        height: 74,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Icon(icon, color: Colors.white, size: 34),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            avatar(),
            const SizedBox(height: 24),
            Text(
              callerName,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isVideo ? 'Incoming video call' : 'Incoming audio call',
              style: const TextStyle(color: Colors.white70, fontSize: 17),
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                button(
                  icon: Icons.call,
                  color: Colors.green,
                  onTap: () => accept(context),
                ),
                const SizedBox(width: 70),
                button(
                  icon: Icons.call_end,
                  color: Colors.red,
                  onTap: () => reject(context),
                ),
              ],
            ),
            const SizedBox(height: 54),
          ],
        ),
      ),
    );
  }
}
