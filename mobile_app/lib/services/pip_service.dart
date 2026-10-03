import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class PipService {
  static const MethodChannel _channel = MethodChannel('freedom/pip');

  static bool isInPip = false;
  static Future<void> Function()? onOpenActiveCall;
  static Future<void> Function(bool near)? onVoiceMessageProximity;
  static bool _pendingOpenActiveCall = false;

  static void init() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'pipChanged') {
        final data = Map<String, dynamic>.from(call.arguments);
        isInPip = data['isInPip'] == true;
        return;
      }

      if (call.method == 'openActiveCall') {
        final handler = onOpenActiveCall;
        if (handler == null) {
          _pendingOpenActiveCall = true;
          return;
        }

        await handler.call();
        return;
      }

      if (call.method == 'voiceMessageProximity') {
        await onVoiceMessageProximity?.call(call.arguments == true);
      }
    });
  }

  static bool takePendingOpenActiveCall() {
    final value = _pendingOpenActiveCall;
    _pendingOpenActiveCall = false;
    return value;
  }

  static Future<void> setCallActive({
    required bool active,
    required bool isVideo,
  }) async {
    try {
      await _channel.invokeMethod('setCallActive', {
        'active': active,
        'isVideo': isVideo,
      });
    } catch (_) {}
  }

  static Future<void> setCallRinging(bool ringing) async {
    try {
      await _channel.invokeMethod('setCallRinging', {'ringing': ringing});
    } catch (_) {}
  }

  static Future<void> dismissCallHandoff() async {
    try {
      await _channel.invokeMethod('dismissCallHandoff');
    } catch (_) {}
  }

  static Future<void> enterPiP() async {
    try {
      await _channel.invokeMethod('enterPiP');
    } catch (_) {}
  }

  /// Sends the current task to the launcher without destroying it. This is the
  /// same Android-level transition as pressing Home and is used while a call
  /// is active, so Back can never tear down the WebRTC call by closing Flutter.
  static Future<void> moveTaskToBack() async {
    try {
      await _channel.invokeMethod('moveTaskToBack');
    } catch (_) {}
  }

  static Future<void> startVoiceMessageProximity() async {
    try {
      await _channel.invokeMethod('startVoiceMessageProximity');
    } catch (_) {}
  }

  static Future<void> stopVoiceMessageProximity() async {
    try {
      await _channel.invokeMethod('stopVoiceMessageProximity');
    } catch (_) {}
  }

  static Future<bool> startCallForegroundService({
    String? callerId,
    String? callerName,
    String? callerAvatar,
    bool isVideo = false,
  }) async {
    try {
      final started = await _channel
          .invokeMethod<bool>('startCallForegroundService', {
            'callerId': callerId,
            'callerName': callerName,
            'callerAvatar': callerAvatar,
            'isVideo': isVideo,
          });
      return started == true;
    } catch (error) {
      debugPrint('CALL FOREGROUND SERVICE START ERROR: $error');
      return false;
    }
  }

  static Future<bool> isCallForegroundServiceRunning() async {
    try {
      return await _channel.invokeMethod<bool>(
            'isCallForegroundServiceRunning',
          ) ==
          true;
    } catch (error) {
      debugPrint('CALL FOREGROUND SERVICE STATUS ERROR: $error');
      return false;
    }
  }

  static Future<void> stopCallForegroundService() async {
    try {
      await _channel.invokeMethod('stopCallForegroundService');
    } catch (_) {}
  }

  static Future<void> startIncomingCallVibration() async {
    try {
      await _channel.invokeMethod('startIncomingCallVibration');
    } catch (_) {}
  }

  static Future<void> stopIncomingCallVibration() async {
    try {
      await _channel.invokeMethod('stopIncomingCallVibration');
    } catch (_) {}
  }
}
