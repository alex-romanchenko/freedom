import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import 'diagnostic_log.dart';

class SocketService {
  static final SocketService instance = SocketService._internal();

  SocketService._internal();

  io.Socket? socket;
  String? joinedUserId;

  Completer<void>? _connectCompleter;
  bool _isConnecting = false;
  // A newly created isolate/process is not proof that the user opened the
  // app. FCM can start Dart while the phone is locked, so presence must stay
  // offline until a real `resumed` lifecycle event confirms the foreground.
  bool _appForeground = false;
  String? _lastAppStateSocketId;
  bool? _lastEmittedAppForeground;
  DateTime? _lastConnectErrorAt;
  Timer? _reconnectTimer;
  bool _allowReconnect = true;
  final Map<String, List<Function(dynamic)>> _eventListeners = {};

  bool get isConnected => socket?.connected == true;

  Future<void> connect({bool force = false}) async {
    if (!force && !_appForeground) {
      performanceLog('SOCKET CONNECT SKIPPED: app is not foreground');
      return;
    }

    _allowReconnect = true;
    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('userId');

    if (userId == null || userId.isEmpty) {
      performanceLog('SOCKET CONNECT STOPPED: userId empty');
      return;
    }

    joinedUserId = userId;

    if (socket != null) {
      if (socket!.connected) {
        performanceLog('SOCKET ALREADY CONNECTED');
        joinUser(userId);
        return;
      }

      if (_isConnecting) {
        performanceLog('SOCKET CONNECT ALREADY IN PROGRESS');
        await _connectCompleter?.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            performanceLog('SOCKET CONNECT IN PROGRESS TIMEOUT');
          },
        );
        return;
      }

      final lastErrorAt = _lastConnectErrorAt;
      if (!force &&
          lastErrorAt != null &&
          DateTime.now().difference(lastErrorAt) <
              const Duration(seconds: 10)) {
        performanceLog('SOCKET CONNECT SKIPPED: recent connect error');
        return;
      }

      performanceLog('SOCKET EXISTS BUT NOT CONNECTED -> CONNECT AGAIN');

      _isConnecting = true;
      _connectCompleter = Completer<void>();
      socket!.connect();

      await _connectCompleter!.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          performanceLog('SOCKET RECONNECT TIMEOUT');
          _isConnecting = false;
        },
      );

      return;
    }

    _isConnecting = true;
    _connectCompleter = Completer<void>();

    socket = io.io(
      ApiConfig.baseUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .enableReconnection()
          // A mobile device can remain without a usable network for hours.
          .setReconnectionAttempts(1000000)
          .setReconnectionDelay(2000)
          .setReconnectionDelayMax(10000)
          .disableAutoConnect()
          .build(),
    );

    socket!.onConnect((_) {
      performanceLog('SOCKET CONNECTED: ${socket!.id}');
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _isConnecting = false;
      _lastConnectErrorAt = null;
      joinUser(joinedUserId ?? userId);
      _emitAppState();

      if (_connectCompleter != null && !_connectCompleter!.isCompleted) {
        _connectCompleter!.complete();
      }
    });

    socket!.onReconnect((_) {
      performanceLog('SOCKET RECONNECTED');
      _lastConnectErrorAt = null;
      joinUser(joinedUserId ?? userId);
      _emitAppState();
    });

    socket!.onDisconnect((_) {
      performanceLog('SOCKET DISCONNECTED');
      _isConnecting = false;
      _scheduleReconnect();
    });

    socket!.onConnectError((data) {
      performanceLog('SOCKET CONNECT ERROR: $data');
      _isConnecting = false;
      _lastConnectErrorAt = DateTime.now();

      if (_connectCompleter != null && !_connectCompleter!.isCompleted) {
        _connectCompleter!.complete();
      }
    });

    // Screens can be created before the first Socket.IO instance exists.
    // Keep their subscriptions and attach them as soon as the socket is
    // created instead of silently dropping the first real-time events.
    for (final entry in _eventListeners.entries) {
      for (final handler in entry.value) {
        socket!.on(entry.key, handler);
      }
    }

    socket!.connect();

    await _connectCompleter!.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        performanceLog('SOCKET CONNECT TIMEOUT');
        _isConnecting = false;
      },
    );
  }

  void joinUser(String userId) {
    joinedUserId = userId;

    if (socket?.connected == true) {
      performanceLog('JOIN USER: $userId');
      socket!.emit('joinUser', userId);
      _emitAppState();
    } else {
      performanceLog('JOIN USER WAITING: socket not connected');
    }
  }

  void setAppForeground(bool value) {
    _appForeground = value;
    _emitAppState();
    if (value && !isConnected) {
      unawaited(connect(force: true));
    }
  }

  void _scheduleReconnect() {
    if (!_allowReconnect ||
        !_appForeground ||
        joinedUserId == null ||
        _reconnectTimer != null) {
      return;
    }

    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      _reconnectTimer = null;
      if (_allowReconnect && _appForeground && !isConnected) {
        unawaited(connect(force: true));
      }
    });
  }

  void _emitAppState() {
    if (socket?.connected != true || joinedUserId == null) return;

    final socketId = socket!.id;
    if (_lastAppStateSocketId == socketId &&
        _lastEmittedAppForeground == _appForeground) {
      return;
    }

    socket!.emit('appState', {'foreground': _appForeground});
    _lastAppStateSocketId = socketId;
    _lastEmittedAppForeground = _appForeground;
  }

  void disconnect() {
    _allowReconnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    socket?.disconnect();
    socket?.dispose();
    socket = null;
    joinedUserId = null;
    _connectCompleter = null;
    _isConnecting = false;
    _appForeground = false;
    _lastAppStateSocketId = null;
    _lastEmittedAppForeground = null;
    _lastConnectErrorAt = null;
  }

  void emit(String event, dynamic data) {
    if (socket?.connected != true) {
      performanceLog('SOCKET EMIT SKIPPED, NOT CONNECTED: $event');
      if (_allowReconnect && _appForeground) {
        unawaited(connect(force: true));
      }
      return;
    }
    socket!.emit(event, data);
  }

  void emitWithAck(
    String event,
    dynamic data,
    void Function(dynamic data) acknowledge,
  ) {
    if (socket?.connected != true) {
      performanceLog('SOCKET EMIT WITH ACK SKIPPED, NOT CONNECTED: $event');
      if (_allowReconnect && _appForeground) {
        unawaited(connect(force: true));
      }
      acknowledge({'ok': false, 'error': 'socket_not_connected'});
      return;
    }

    socket!.emitWithAck(event, data, ack: acknowledge);
  }

  void on(String event, Function(dynamic) handler) {
    _eventListeners[event] = [handler];
    socket?.off(event);
    socket?.on(event, handler);
  }

  void listen(String event, Function(dynamic) handler) {
    final handlers = _eventListeners.putIfAbsent(event, () => []);
    if (handlers.any((item) => item == handler)) return;
    handlers.add(handler);
    socket?.on(event, handler);
  }

  void unlisten(String event, Function(dynamic) handler) {
    final handlers = _eventListeners[event];
    handlers?.removeWhere((item) => item == handler);
    if (handlers?.isEmpty == true) _eventListeners.remove(event);
    socket?.off(event, handler);
  }

  void off(String event) {
    _eventListeners.remove(event);
    socket?.off(event);
  }
}
