import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_callkit_incoming/entities/android_params.dart';
import 'package:flutter_callkit_incoming/entities/call_event.dart';
import 'package:flutter_callkit_incoming/entities/call_kit_params.dart';
import 'package:flutter_callkit_incoming/entities/notification_params.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import 'api_http_client.dart';
import 'diagnostic_log.dart';
import '../services/call_manager.dart';
import '../services/pip_service.dart';
import '../services/session_service.dart';
import '../services/socket_service.dart';
import '../utils/identity_colors.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  ui.DartPluginRegistrant.ensureInitialized();

  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp();
  }

  await PushService.handleRemoteMessage(message);
}

@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse response) {
  PushService.handleNotificationResponse(response);
}

class PushService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  static const MethodChannel _nativeChannel = MethodChannel('freedom/pip');
  static const Uuid _uuid = Uuid();
  static const String replyActionId = 'reply_message';
  static const String markReadActionId = 'mark_read';
  static const int acceptedCallMarkerTtlMs = 2 * 60 * 1000;
  static const int rejectedCallMarkerTtlMs = 2500;
  static const int batteryOptimizationPromptIntervalMs =
      30 * 24 * 60 * 60 * 1000;
  static bool _localNotificationsReady = false;
  static Function(dynamic)? _pendingCallIceHandler;
  static bool _callTerminationSocketListenersAttached = false;
  static bool _backgroundHandlerRegistered = false;

  static void registerBackgroundHandler() {
    if (_backgroundHandlerRegistered) return;
    _backgroundHandlerRegistered = true;
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  static Future<void> Function()? onMessageNavigationRequested;
  static Future<void> Function()? onAcceptedCallReady;
  static String? _acceptingCallSessionId;
  static String? _activeConversationId;

  static void setActiveConversation(Object? conversationId) {
    _activeConversationId = conversationId?.toString();
  }

  static void _startPendingCallIceListener() {
    if (_pendingCallIceHandler != null) return;

    _pendingCallIceHandler = (data) {
      if (data == null || data['candidate'] == null) return;

      final candidate = Map<String, dynamic>.from(data['candidate']);
      CallManager.instance.addPendingIncomingIceCandidate(candidate);
      performanceLog('CALLKIT ICE CANDIDATE BUFFERED');
    };

    SocketService.instance.listen('iceCandidate', _pendingCallIceHandler!);
  }

  static void stopPendingCallIceListener() {
    final handler = _pendingCallIceHandler;
    if (handler == null) return;

    SocketService.instance.unlisten('iceCandidate', handler);
    _pendingCallIceHandler = null;
  }

  static Future<void> init() async {
    registerBackgroundHandler();

    _attachCallTerminationSocketListeners();

    await ensureLocalNotificationsInitialized();

    final token = await _messaging.getToken();
    performanceLog('FCM TOKEN: $token');

    _messaging.onTokenRefresh.listen((refreshedToken) async {
      performanceLog('FCM TOKEN REFRESHED');
      await sendTokenToServer(fcmToken: refreshedToken);
    });

    FirebaseMessaging.onMessage.listen((message) async {
      performanceLog('FCM FOREGROUND MESSAGE: ${message.data}');
      if (!await hasLocalSession()) {
        performanceLog('FCM FOREGROUND MESSAGE IGNORED: no local session');
        return;
      }
      if (message.data['type'] == 'message') {
        final conversationId = message.data['conversationId']?.toString();
        if (conversationId != null && conversationId == _activeConversationId) {
          await markConversationReadFromNotification(message.data);
          await cancelMessageNotification(conversationId);
          return;
        }
        await showForegroundMessageNotification(message);
        return;
      }

      if (message.data['type'] == 'reaction') {
        await showForegroundMessageNotification(message);
        return;
      }

      if (message.data['type'] == 'call_cancel') {
        await handleCallCancel(message.data);
        if (message.data['missedNotification'] == 'true') {
          await showForegroundMissedCallNotification(message);
        }
        return;
      }

      if (message.data['type'] == 'missed_call') {
        await handleMissedCall(message.data);
        await showForegroundMissedCallNotification(message);
        return;
      }

      if (message.data['type'] == 'incoming_call') {
        await showIncomingCall(message);
        return;
      }
      // Коли додаток відкритий, дзвінок приходить через Socket.IO.
      // CallKit тут не показуємо, щоб не було дубля.
    });

    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      performanceLog('FCM OPENED APP: ${message.data}');
      saveNotificationNavigation(message.data);
    });

    final localLaunchDetails = await _localNotifications
        .getNotificationAppLaunchDetails();
    final localLaunchResponse = localLaunchDetails?.notificationResponse;
    if (localLaunchDetails?.didNotificationLaunchApp == true &&
        localLaunchResponse != null) {
      await handleNotificationResponse(localLaunchResponse);
    }

    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) {
      await saveNotificationNavigation(initialMessage.data);
    }

    FlutterCallkitIncoming.onEvent.listen((event) async {
      if (event == null) return;

      performanceLog('CALLKIT EVENT: ${event.event}');
      performanceLog('CALLKIT BODY: ${event.body}');

      switch (event.event) {
        case Event.actionCallAccept:
          await PipService.stopIncomingCallVibration();
          await _handleCallAccept(event);
          break;

        case Event.actionCallDecline:
          await PipService.stopIncomingCallVibration();
          await _handleCallDecline(event);
          break;

        case Event.actionCallTimeout:
          await PipService.stopIncomingCallVibration();
          await _handleCallDecline(event);
          break;

        case Event.actionCallEnded:
          performanceLog('CALLKIT ENDED');
          break;

        default:
          break;
      }
    });
  }

  /// Socket.IO handles devices that are already connected; FCM remains the
  /// fallback for backgrounded devices.  Keeping this listener outside a
  /// particular call screen makes cancellation work for CallKit as well.
  static void _attachCallTerminationSocketListeners() {
    if (_callTerminationSocketListenersAttached) return;
    _callTerminationSocketListenersAttached = true;

    void closeCallOnThisDevice(dynamic event) {
      final data = event is Map
          ? Map<String, dynamic>.from(event)
          : <String, dynamic>{};
      unawaited(
        handleCallCancel({
          'callerId': data['callerId'] ?? data['from'],
          'callSessionId': data['callSessionId'],
          'reason': data['reason'],
        }),
      );
    }

    SocketService.instance.listen('callEnded', closeCallOnThisDevice);
    SocketService.instance.listen(
      'callAnsweredOnOtherDevice',
      closeCallOnThisDevice,
    );
    SocketService.instance.listen(
      'callHandledOnOtherDevice',
      closeCallOnThisDevice,
    );
  }

  static Future<void> requestNotificationPermission() async {
    await FlutterCallkitIncoming.requestNotificationPermission({
      'rationaleMessagePermission':
          'Freedom needs notification permission for messages and calls.',
      'postNotificationMessageRequired':
          'Allow notifications to receive messages and incoming calls.',
    });

    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    performanceLog('FCM permission: ${settings.authorizationStatus}');
  }

  static Future<void> ensureLocalNotificationsInitialized() async {
    if (_localNotificationsReady) return;

    await _localNotifications.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_stat_freedom'),
      ),
      onDidReceiveNotificationResponse: handleNotificationResponse,
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          AndroidNotificationChannel(
            'messages',
            await notificationWord('messages_channel'),
            description: await notificationWord('messages_channel_description'),
            importance: Importance.high,
          ),
        );

    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          AndroidNotificationChannel(
            'missed_calls',
            await notificationWord('missed_calls'),
            description: await notificationWord(
              'missed_calls_channel_description',
            ),
            importance: Importance.high,
          ),
        );

    _localNotificationsReady = true;
  }

  static Future<void> checkAcceptedCallOnLaunch() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final acceptedAt = prefs.getInt('nativeCallAcceptedAt');

      if (acceptedAt == null ||
          DateTime.now().millisecondsSinceEpoch - acceptedAt >
              acceptedCallMarkerTtlMs) {
        if (acceptedAt != null) {
          await prefs.remove('nativeCallAcceptedAt');
          await prefs.remove('nativeCallAcceptedSessionId');
        }
        performanceLog('NO NATIVE CALL ACCEPT MARKER');
        return;
      }

      final savedExtraString = prefs.getString('lastIncomingCallExtra');

      if (savedExtraString == null) {
        performanceLog('NO LAST INCOMING CALL EXTRA');
        return;
      }

      final extra = Map<String, dynamic>.from(jsonDecode(savedExtraString));

      performanceLog('USING LAST INCOMING CALL EXTRA: $extra');

      await _handleCallAcceptFromExtra(extra);
    } catch (e) {
      performanceLog('CHECK ACCEPTED CALL ERROR: $e');
    }
  }

  static Future<void> showForegroundMessageNotification(
    RemoteMessage message,
  ) async {
    await ensureLocalNotificationsInitialized();

    final data = message.data;
    final title = data['senderName']?.toString().trim().isNotEmpty == true
        ? data['senderName'].toString()
        : data['title']?.toString() ?? 'Freedom';
    final body = await messagePreviewText(data);
    final avatarPath = await downloadCircularNotificationAvatar(
      ApiConfig.fileUrl(data['senderAvatar']?.toString()),
      'avatar_${data['senderId'] ?? DateTime.now().millisecondsSinceEpoch}',
      name: title,
      seed: data['senderId']?.toString() ?? title,
    );
    final conversationId = data['conversationId']?.toString() ?? 'message';
    final notificationId = stableNotificationId('message_$conversationId');
    await createConversationShortcut(
      conversationId: conversationId,
      name: title,
      avatarPath: avatarPath,
    );
    final senderPerson = Person(
      name: title,
      key: data['senderId']?.toString(),
      important: true,
      icon: avatarPath == null ? null : BitmapFilePathAndroidIcon(avatarPath),
    );
    final groupName = data['groupName']?.toString().trim();
    final styleInformation = MessagingStyleInformation(
      const Person(name: 'Freedom', key: 'freedom_user'),
      conversationTitle: groupName == null || groupName.isEmpty
          ? null
          : data['title']?.toString(),
      groupConversation: groupName != null && groupName.isNotEmpty,
      messages: [Message(body, DateTime.now(), senderPerson)],
    );

    await _localNotifications.show(
      notificationId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'messages',
          await notificationWord('messages_channel'),
          channelDescription: await notificationWord(
            'messages_channel_description',
          ),
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.message,
          icon: '@drawable/ic_stat_freedom',
          largeIcon: avatarPath == null
              ? null
              : FilePathAndroidBitmap(avatarPath),
          shortcutId: 'conversation_$conversationId',
          tag: 'conversation_$conversationId',
          onlyAlertOnce: false,
          styleInformation: styleInformation,
          actions: message.data['messageRequest'] == 'true'
              ? []
              : [
                  AndroidNotificationAction(
                    replyActionId,
                    await notificationWord('reply'),
                    showsUserInterface: true,
                    cancelNotification: true,
                  ),
                  AndroidNotificationAction(
                    markReadActionId,
                    await notificationWord('mark_read'),
                    showsUserInterface: false,
                    cancelNotification: true,
                  ),
                ],
        ),
      ),
      payload: jsonEncode(message.data),
    );
  }

  static Future<void> handleNotificationResponse(
    NotificationResponse response,
  ) async {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;

    try {
      final data = Map<String, dynamic>.from(jsonDecode(payload));

      if (response.actionId == markReadActionId) {
        await markConversationReadFromNotification(data);
        return;
      }

      await saveNotificationNavigation(data);
    } catch (error) {
      performanceLog('LOCAL NOTIFICATION PAYLOAD ERROR: $error');
    }
  }

  static Future<void> markConversationReadFromNotification(
    Map<String, dynamic> data,
  ) async {
    if (data['messageRequest'] == 'true') return;
    final conversationId = data['conversationId']?.toString();
    if (conversationId == null || conversationId.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final jwtToken = prefs.getString('token');
    if (jwtToken == null || jwtToken.isEmpty) return;

    try {
      final response = await appHttpClient.post(
        Uri.parse(ApiConfig.api('/messages/$conversationId/read')),
        headers: {'Authorization': 'Bearer $jwtToken'},
      );
      performanceLog('PUSH MARK READ STATUS: ${response.statusCode}');
    } catch (error) {
      performanceLog('PUSH MARK READ ERROR: $error');
    }
  }

  static Future<String> messagePreviewText(Map<String, dynamic> data) async {
    if (data['messageRequest'] == 'true') {
      final prefs = await SharedPreferences.getInstance();
      return AppStrings.value(
        prefs.getString('appLanguage') ?? 'en',
        'message_request_notification',
      );
    }
    if (data['type'] == 'reaction') {
      final reaction = data['reaction']?.toString().trim() ?? '';
      final prefs = await SharedPreferences.getInstance();
      final target = data['reactionTarget']?.toString() ?? 'message';
      final language = prefs.getString('appLanguage') ?? 'en';
      final targetText = switch (language) {
        'uk' => switch (target) {
          'photo' => 'ваше фото',
          'video' => 'ваше відео',
          'voice' => 'ваше голосове повідомлення',
          'music' => 'вашу музику',
          'file' => 'ваш файл',
          _ => 'ваше повідомлення',
        },
        'ru' => switch (target) {
          'photo' => 'ваше фото',
          'video' => 'ваше видео',
          'voice' => 'ваше голосовое сообщение',
          'music' => 'вашу музыку',
          'file' => 'ваш файл',
          _ => 'ваше сообщение',
        },
        _ => switch (target) {
          'photo' => 'your photo',
          'video' => 'your video',
          'voice' => 'your voice message',
          'music' => 'your music',
          'file' => 'your file',
          _ => 'your message',
        },
      };
      return switch (language) {
        'uk' => 'відреагував(ла) $reaction на $targetText',
        'ru' => 'поставил(а) $reaction на $targetText',
        _ => 'reacted $reaction to $targetText',
      };
    }
    final text = data['messageText']?.toString().trim();
    if (text != null && text.isNotEmpty) return text;

    final mediaType = data['mediaType']?.toString();
    switch (mediaType) {
      case 'image':
        return notificationWord('photo');
      case 'video':
        return notificationWord('video');
      case 'voice':
        return notificationWord('voice');
      case 'music':
        return notificationWord('music');
      case 'file':
        final fileName = data['fileName']?.toString().trim();
        return fileName == null || fileName.isEmpty
            ? notificationWord('file')
            : fileName;
      default:
        final fallback = data['body']?.toString().trim();
        return fallback == null || fallback.isEmpty
            ? notificationWord('new_message')
            : fallback;
    }
  }

  static Future<String> notificationWord(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final language = prefs.getString('appLanguage') ?? 'en';
    const words = {
      'en': {
        'reply': 'Reply',
        'mark_read': 'Mark as read',
        'photo': 'Photo',
        'video': 'Video',
        'voice': 'Voice message',
        'music': 'Music',
        'file': 'File',
        'new_message': 'New message',
        'accept': 'Accept',
        'decline': 'Decline',
        'missed_call': 'Missed call',
        'call_back': 'Call back',
        'incoming_calls': 'Incoming calls',
        'missed_calls': 'Missed calls',
        'missed_audio_call_from': 'Missed audio call from {name}',
        'missed_video_call_from': 'Missed video call from {name}',
        'messages_channel': 'Messages',
        'messages_channel_description': 'Incoming chat messages',
        'missed_calls_channel_description': 'Missed audio and video calls',
      },
      'uk': {
        'reply': 'Відповісти',
        'mark_read': 'Позначити як прочитане',
        'photo': 'Фото',
        'video': 'Відео',
        'voice': 'Голосове повідомлення',
        'music': 'Музика',
        'file': 'Файл',
        'new_message': 'Нове повідомлення',
        'accept': 'Прийняти',
        'decline': 'Відхилити',
        'missed_call': 'Пропущений виклик',
        'call_back': 'Передзвонити',
        'incoming_calls': 'Вхідні виклики',
        'missed_calls': 'Пропущені виклики',
        'missed_audio_call_from': 'Пропущений аудіовиклик від {name}',
        'missed_video_call_from': 'Пропущений відеовиклик від {name}',
        'messages_channel': 'Повідомлення',
        'messages_channel_description': 'Вхідні повідомлення чату',
        'missed_calls_channel_description': 'Пропущені аудіо- та відеовиклики',
      },
      'ru': {
        'reply': 'Ответить',
        'mark_read': 'Отметить как прочитанное',
        'photo': 'Фото',
        'video': 'Видео',
        'voice': 'Голосовое сообщение',
        'music': 'Музыка',
        'file': 'Файл',
        'new_message': 'Новое сообщение',
        'accept': 'Принять',
        'decline': 'Отклонить',
        'missed_call': 'Пропущенный вызов',
        'call_back': 'Перезвонить',
        'incoming_calls': 'Входящие вызовы',
        'missed_calls': 'Пропущенные вызовы',
        'missed_audio_call_from': 'Пропущенный аудиовызов от {name}',
        'missed_video_call_from': 'Пропущенный видеовызов от {name}',
        'messages_channel': 'Сообщения',
        'messages_channel_description': 'Входящие сообщения чата',
        'missed_calls_channel_description': 'Пропущенные аудио- и видеовызовы',
      },
    };
    return words[language]?[key] ?? words['en']![key] ?? key;
  }

  static Future<String?> downloadNotificationImage(
    String imageUrl,
    String fileName,
  ) async {
    if (imageUrl.isEmpty) return null;

    try {
      final response = await appHttpClient.get(Uri.parse(imageUrl));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;

      final directory = await getTemporaryDirectory();
      final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final file = File('${directory.path}/notification_$safeName.jpg');
      await file.writeAsBytes(response.bodyBytes, flush: true);
      return file.path;
    } catch (error) {
      performanceLog('NOTIFICATION IMAGE DOWNLOAD ERROR: $error');
      return null;
    }
  }

  static Future<String?> downloadCircularNotificationAvatar(
    String imageUrl,
    String fileName, {
    String name = '',
    String seed = '',
  }) async {
    final directory = await getApplicationSupportDirectory();
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final file = File(
      '${directory.path}/notification_avatars/avatar_$safeName.png',
    );

    Future<String?> cachedAvatar() async {
      try {
        if (await file.exists() && await file.length() > 0) {
          return file.path;
        }
      } catch (_) {}
      return null;
    }

    if (imageUrl.isEmpty) {
      return generateDefaultNotificationAvatar(
        file: file,
        name: name,
        seed: seed.isEmpty ? fileName : seed,
      );
    }

    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        final response = await http
            .get(Uri.parse(imageUrl))
            .timeout(const Duration(seconds: 8));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          performanceLog(
            'NOTIFICATION AVATAR HTTP ${response.statusCode}: '
            '$imageUrl (attempt $attempt)',
          );
          if (attempt < 2) {
            await Future<void>.delayed(const Duration(milliseconds: 300));
          }
          continue;
        }

        final codec = await ui.instantiateImageCodec(
          response.bodyBytes,
          targetWidth: 256,
        );
        final frame = await codec.getNextFrame();
        final image = frame.image;
        const outputSize = 160.0;
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        final dstRect = ui.Rect.fromLTWH(0, 0, outputSize, outputSize);
        final srcWidth = image.width.toDouble();
        final srcHeight = image.height.toDouble();
        final cropSize = math.min(srcWidth, srcHeight);
        final srcRect = ui.Rect.fromLTWH(
          (srcWidth - cropSize) / 2,
          (srcHeight - cropSize) / 2,
          cropSize,
          cropSize,
        );

        canvas.clipPath(ui.Path()..addOval(dstRect));
        canvas.drawImageRect(
          image,
          srcRect,
          dstRect,
          ui.Paint()
            ..isAntiAlias = true
            ..filterQuality = ui.FilterQuality.high,
        );

        final picture = recorder.endRecording();
        final circularImage = await picture.toImage(
          outputSize.toInt(),
          outputSize.toInt(),
        );
        final pngBytes = await circularImage.toByteData(
          format: ui.ImageByteFormat.png,
        );

        image.dispose();
        circularImage.dispose();
        picture.dispose();
        codec.dispose();

        if (pngBytes == null) continue;

        await file.parent.create(recursive: true);
        await file.writeAsBytes(pngBytes.buffer.asUint8List(), flush: true);
        return file.path;
      } catch (error) {
        performanceLog(
          'NOTIFICATION AVATAR DOWNLOAD ERROR (attempt $attempt): $error',
        );
        if (attempt < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
      }
    }

    return cachedAvatar();
  }

  static Future<String?> generateDefaultNotificationAvatar({
    required File file,
    required String name,
    required String seed,
  }) async {
    try {
      const size = 160.0;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final background = IdentityColors.avatarBackground(seed);
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, size, size),
        ui.Paint()..color = background,
      );
      final trimmed = name.trim();
      final initial = trimmed.isEmpty
          ? '?'
          : trimmed.substring(0, 1).toUpperCase();
      final paragraph =
          (ui.ParagraphBuilder(
                  ui.ParagraphStyle(textAlign: ui.TextAlign.center),
                )
                ..pushStyle(
                  ui.TextStyle(
                    color: const ui.Color(0xffffffff),
                    fontSize: 76,
                    fontWeight: ui.FontWeight.w700,
                  ),
                )
                ..addText(initial))
              .build()
            ..layout(const ui.ParagraphConstraints(width: size));
      canvas.drawParagraph(
        paragraph,
        ui.Offset(0, (size - paragraph.height) / 2),
      );
      final image = await recorder.endRecording().toImage(
        size.toInt(),
        size.toInt(),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) return null;
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      return file.path;
    } catch (error) {
      performanceLog('NOTIFICATION DEFAULT AVATAR ERROR: $error');
      return null;
    }
  }

  static Future<void> createConversationShortcut({
    required String conversationId,
    required String name,
    required String? avatarPath,
  }) async {
    try {
      await _nativeChannel.invokeMethod('createConversationShortcut', {
        'conversationId': conversationId,
        'name': name,
        'avatarPath': avatarPath,
      });
    } catch (error) {
      performanceLog('CONVERSATION SHORTCUT ERROR: $error');
    }
  }

  static int stableNotificationId(String value) {
    var hash = 0;
    for (final codeUnit in value.codeUnits) {
      hash = 0x1fffffff & (hash + codeUnit);
      hash = 0x1fffffff & (hash + ((0x0007ffff & hash) << 10));
      hash ^= hash >> 6;
    }
    hash = 0x1fffffff & (hash + ((0x03ffffff & hash) << 3));
    hash ^= hash >> 11;
    hash = 0x1fffffff & (hash + ((0x00003fff & hash) << 15));
    return hash == 0 ? 1 : hash;
  }

  static Future<void> cancelMessageNotification(Object conversationId) async {
    await ensureLocalNotificationsInitialized();
    final id = conversationId.toString();
    await _localNotifications.cancel(
      stableNotificationId('message_$id'),
      tag: 'conversation_$id',
    );

    // Notification payloads are displayed by Android's FCM service, not by
    // flutter_local_notifications. Ask the native side to cancel every active
    // system notification bearing this conversation tag as well.
    if (Platform.isAndroid) {
      try {
        await _nativeChannel.invokeMethod<void>('cancelMessageNotification', {
          'conversationId': id,
        });
      } catch (error) {
        performanceLog('SYSTEM MESSAGE NOTIFICATION CANCEL ERROR: $error');
      }
    }
  }

  static Future<void> saveMessageNavigation(Map<String, dynamic> data) async {
    final type = data['type'];
    if (type != 'message' && type != 'reaction') return;

    final conversationId = data['conversationId']?.toString();
    if (conversationId == null || conversationId.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await prefs.setString('pendingMessageConversationId', conversationId);

    final senderId = data['senderId']?.toString();
    if (senderId != null && senderId.isNotEmpty) {
      await prefs.setString('pendingMessageCallerId', senderId);
    }

    final callback = onMessageNavigationRequested;
    if (callback != null) {
      unawaited(callback());
    }
  }

  static Future<void> saveNotificationNavigation(
    Map<String, dynamic> data,
  ) async {
    if (data['type'] == 'message' || data['type'] == 'reaction') {
      await saveMessageNavigation(data);
      return;
    }

    final isMissedCall =
        data['type'] == 'missed_call' ||
        (data['type'] == 'call_cancel' && data['missedNotification'] == 'true');
    if (!isMissedCall) return;

    final callerId = data['callerId']?.toString();
    if (callerId == null || callerId.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pendingMessageCallerId', callerId);

    final callback = onMessageNavigationRequested;
    if (callback != null) {
      unawaited(callback());
    }
  }

  static Future<void> _handleCallDecline(CallEvent event) async {
    final prefs = await SharedPreferences.getInstance();
    final bodyExtra = Map<String, dynamic>.from(event.body['extra'] ?? {});
    Map<String, dynamic> extra = bodyExtra;

    if (extra.isEmpty) {
      final savedExtraString = prefs.getString('lastIncomingCallExtra');
      if (savedExtraString != null) {
        try {
          extra = Map<String, dynamic>.from(jsonDecode(savedExtraString));
        } catch (_) {}
      }
    }

    final callerId = extra['callerId']?.toString();
    final callSessionId = extra['callSessionId']?.toString();
    final currentUserId = prefs.getString('userId');
    final jwtToken = prefs.getString('token');

    if (callerId != null && callerId.isNotEmpty) {
      await markRejectedCall(callerId);
    }

    var rejectSent = false;

    if (callerId != null && callerId.isNotEmpty && jwtToken != null) {
      try {
        final response = await appHttpClient.post(
          Uri.parse(ApiConfig.api('/calls/reject')),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $jwtToken',
          },
          body: jsonEncode({
            'callerId': callerId,
            'callSessionId': callSessionId,
          }),
        );

        rejectSent = response.statusCode >= 200 && response.statusCode < 300;
        performanceLog(
          'CALLKIT HTTP REJECT STATUS: ${response.statusCode} body=${response.body}',
        );
      } catch (e) {
        performanceLog('CALLKIT HTTP REJECT ERROR: $e');
      }
    }

    if (!rejectSent && callerId != null && currentUserId != null) {
      // Declining from CallKit is an explicit background-call action.
      await SocketService.instance.connect(force: true);

      if (SocketService.instance.isConnected) {
        SocketService.instance.emit('rejectCall', {
          'to': callerId,
          'from': currentUserId,
          'callSessionId': callSessionId,
        });

        performanceLog(
          'CALLKIT SOCKET REJECT SENT: to=$callerId from=$currentUserId',
        );
      } else {
        performanceLog('CALLKIT SOCKET REJECT SKIPPED: socket not connected');
      }
    }

    await prefs.remove('lastIncomingCallExtra');
    await prefs.remove('pendingAcceptedCall');
    await prefs.remove('pendingAcceptedConversation');
    final shownSessionId = prefs.getString('lastShownIncomingCallSessionId');
    if (callSessionId == null ||
        callSessionId.isEmpty ||
        shownSessionId == callSessionId) {
      await prefs.remove('lastShownIncomingCallSessionId');
    }
    await PipService.setCallActive(active: false, isVideo: false);
    await PipService.stopIncomingCallVibration();
    await PipService.stopCallForegroundService();
    await FlutterCallkitIncoming.endAllCalls();
  }

  static Future<void> _handleCallAccept(CallEvent event) async {
    final extra = Map<String, dynamic>.from(event.body['extra'] ?? {});
    await _handleCallAcceptFromExtra(extra);
  }

  static Future<void> _handleCallAcceptFromExtra(
    Map<String, dynamic> extra,
  ) async {
    final sessionKey = extra['callSessionId']?.toString().isNotEmpty == true
        ? extra['callSessionId'].toString()
        : 'caller:${extra['callerId']}';
    if (_acceptingCallSessionId == sessionKey) {
      performanceLog('CALLKIT ACCEPT IGNORED: already processing $sessionKey');
      return;
    }
    _acceptingCallSessionId = sessionKey;

    try {
      final callerId = extra['callerId']?.toString();
      await PipService.stopIncomingCallVibration();

      if (callerId == null || callerId.isEmpty) {
        performanceLog('CALLKIT ACCEPT ERROR: callerId empty');
        return;
      }

      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('acceptedCallCallerId', callerId);
      await prefs.setInt(
        'acceptedCallAt',
        DateTime.now().millisecondsSinceEpoch,
      );
      final acceptedCallSessionId = extra['callSessionId']?.toString();
      if (acceptedCallSessionId != null && acceptedCallSessionId.isNotEmpty) {
        await prefs.setString('acceptedCallSessionId', acceptedCallSessionId);
      }
      performanceLog('CALLKIT ACCEPT MARKED: callerId=$callerId');

      final acceptedWithVideo =
          extra['withVideo'] == true || extra['withVideo'] == 'true';
      await PipService.setCallActive(active: true, isVideo: acceptedWithVideo);

      final jwtToken = prefs.getString('token');

      if (jwtToken == null || jwtToken.isEmpty) {
        performanceLog('CALLKIT ACCEPT ERROR: jwt token empty');
        await clearAcceptedCallMarker();
        await PipService.setCallActive(active: false, isVideo: false);
        return;
      }

      // Accepting from CallKit must be able to establish signaling while the
      // activity is still backgrounded/locked.
      await SocketService.instance.connect(force: true);
      _startPendingCallIceListener();

      final response = await appHttpClient.get(
        Uri.parse(ApiConfig.api('/pending-call/$callerId')),
        headers: {'Authorization': 'Bearer $jwtToken'},
      );

      performanceLog('PENDING CALL STATUS: ${response.statusCode}');
      performanceLog('PENDING CALL BODY: ${response.body}');

      if (response.statusCode != 200) {
        stopPendingCallIceListener();
        await clearAcceptedCallMarker();
        await PipService.setCallActive(active: false, isVideo: false);
        await FlutterCallkitIncoming.endAllCalls();
        return;
      }

      final data = jsonDecode(response.body);

      final offer = Map<String, dynamic>.from(data['offer']);
      final withVideo = data['withVideo'] == true;
      final iceCandidates = data['iceCandidates'] is List
          ? (data['iceCandidates'] as List)
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList()
          : <Map<String, dynamic>>[];

      performanceLog('PENDING CALL ICE CANDIDATES: ${iceCandidates.length}');

      final callerName = extra['callerName']?.toString().isNotEmpty == true
          ? extra['callerName'].toString()
          : 'User $callerId';

      final callerAvatar = extra['callerAvatar']?.toString();

      final callData = {
        'from': int.tryParse(callerId) ?? callerId,
        'offer': offer,
        'withVideo': withVideo,
        'callCreatedAtMs': data['callCreatedAtMs'],
        'callSessionId': data['callSessionId'],
        'iceCandidates': iceCandidates,
        'caller': {
          'id': int.tryParse(callerId) ?? callerId,
          'username': callerName,
          'display_name': callerName,
          'avatar': callerAvatar,
        },
      };

      await prefs.setString('pendingAcceptedCall', jsonEncode(callData));
      await prefs.setString(
        'pendingAcceptedConversation',
        jsonEncode({
          'id': 0,
          'userId': int.tryParse(callerId),
          'displayName': callerName,
          'username': null,
          'avatar': callerAvatar,
          'lastMessageText': null,
          'unreadCount': 0,
          'type': null,
        }),
      );
      await prefs.remove('lastIncomingCallExtra');
      await prefs.remove('nativeCallAcceptedAt');
      await prefs.remove('nativeCallAcceptedSessionId');

      performanceLog('CALLKIT ACCEPT SAVED FOR MAIN SCREEN');
      final callback = onAcceptedCallReady;
      if (callback != null) {
        unawaited(callback());
      }
    } catch (e) {
      performanceLog('CALLKIT ACCEPT ERROR: $e');
      stopPendingCallIceListener();
      await clearAcceptedCallMarker();
      await PipService.setCallActive(active: false, isVideo: false);
      await PipService.stopIncomingCallVibration();
      await FlutterCallkitIncoming.endAllCalls();
    } finally {
      if (_acceptingCallSessionId == sessionKey) {
        _acceptingCallSessionId = null;
      }
    }
  }

  static Future<void> clearAcceptedCallMarker() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('acceptedCallCallerId');
    await prefs.remove('acceptedCallAt');
    await prefs.remove('acceptedCallSessionId');
  }

  static Future<void> markRejectedCall(String callerId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('rejectedCallCallerId', callerId);
    await prefs.setInt('rejectedCallAt', DateTime.now().millisecondsSinceEpoch);
  }

  static Future<void> clearRejectedCallMarker() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('rejectedCallCallerId');
    await prefs.remove('rejectedCallAt');
  }

  static Future<bool> isRecentlyRejectedCaller(String callerId) async {
    final prefs = await SharedPreferences.getInstance();
    final rejectedCallerId = prefs.getString('rejectedCallCallerId');
    final rejectedAt = prefs.getInt('rejectedCallAt') ?? 0;

    if (rejectedCallerId != callerId) return false;

    final age = DateTime.now().millisecondsSinceEpoch - rejectedAt;
    if (age > rejectedCallMarkerTtlMs) {
      await clearRejectedCallMarker();
      return false;
    }

    return true;
  }

  static Future<bool> isRecentlyAcceptedCaller(String callerId) async {
    final prefs = await SharedPreferences.getInstance();
    final acceptedCallerId = prefs.getString('acceptedCallCallerId');
    final acceptedAt = prefs.getInt('acceptedCallAt') ?? 0;

    if (acceptedCallerId != callerId) return false;

    final age = DateTime.now().millisecondsSinceEpoch - acceptedAt;
    if (age > acceptedCallMarkerTtlMs) {
      await clearAcceptedCallMarker();
      return false;
    }

    return true;
  }

  static Future<String?> getToken() async {
    return await _messaging.getToken();
  }

  static Future<void> handleRemoteMessage(RemoteMessage message) async {
    if (!await hasLocalSession()) {
      performanceLog('FCM MESSAGE IGNORED: no local session ${message.data}');
      return;
    }

    if (message.data['type'] == 'message' ||
        message.data['type'] == 'reaction') {
      // Notification+data payloads are rendered by Android itself while the
      // app is backgrounded.  Showing another local notification here would
      // duplicate it on devices where Flutter gets a background callback too.
      if (message.notification != null) return;
      await showForegroundMessageNotification(message);
      return;
    }

    if (message.data['type'] == 'incoming_call') {
      await showIncomingCall(message);
      return;
    }

    if (message.data['type'] == 'call_cancel') {
      await handleCallCancel(message.data);
      if (message.data['missedNotification'] == 'true') {
        await showForegroundMissedCallNotification(message);
      }
      return;
    }

    if (message.data['type'] == 'missed_call') {
      await handleMissedCall(message.data);
      await showForegroundMissedCallNotification(message);
    }
  }

  static Future<void> handleMissedCall(Map<String, dynamic> data) async {
    await handleCallCancel(data);
  }

  static Future<void> showForegroundMissedCallNotification(
    RemoteMessage message,
  ) async {
    await ensureLocalNotificationsInitialized();

    final callerName = message.data['callerName']?.toString();
    final callerId = message.data['callerId']?.toString() ?? 'unknown';
    final withVideo = message.data['withVideo'] == 'true';
    final title = await notificationWord('missed_call');
    final body = (await notificationWord(
      withVideo ? 'missed_video_call_from' : 'missed_audio_call_from',
    )).replaceAll('{name}', callerName ?? '');
    final avatarPath = await downloadCircularNotificationAvatar(
      ApiConfig.fileUrl(message.data['callerAvatar']?.toString()),
      'missed_call_$callerId',
      name: callerName ?? title,
      seed: callerId,
    );
    final shortcutConversationId = 'call_$callerId';
    await createConversationShortcut(
      conversationId: shortcutConversationId,
      name: callerName?.trim().isNotEmpty == true ? callerName! : title,
      avatarPath: avatarPath,
    );
    final person = Person(
      name: callerName?.trim().isNotEmpty == true ? callerName! : title,
      key: callerId,
      important: true,
      icon: avatarPath == null ? null : BitmapFilePathAndroidIcon(avatarPath),
    );
    final styleInformation = MessagingStyleInformation(
      const Person(name: 'Freedom', key: 'freedom_user'),
      messages: [Message(body, DateTime.now(), person)],
    );

    await _localNotifications.show(
      stableNotificationId('missed_call_$callerId'),
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          'missed_calls',
          await notificationWord('missed_calls'),
          channelDescription: await notificationWord(
            'missed_calls_channel_description',
          ),
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.missedCall,
          icon: '@drawable/ic_stat_freedom',
          shortcutId: 'conversation_$shortcutConversationId',
          tag: 'missed_call_$callerId',
          styleInformation: styleInformation,
        ),
      ),
      payload: jsonEncode(message.data),
    );
  }

  static Future<void> handleCallCancel(Map<String, dynamic> data) async {
    final callerId = data['callerId']?.toString();
    final eventSessionId = data['callSessionId']?.toString();
    final reason = data['reason']?.toString();
    final prefs = await SharedPreferences.getInstance();

    final acceptedSessionId = prefs.getString('acceptedCallSessionId');
    final activeCallSessionId = CallManager.instance.service?.callSessionId;
    if (reason == 'answered_elsewhere' &&
        eventSessionId != null &&
        eventSessionId.isNotEmpty &&
        (eventSessionId == acceptedSessionId ||
            eventSessionId == activeCallSessionId)) {
      performanceLog(
        'CALL CANCEL IGNORED: this device accepted session=$eventSessionId',
      );
      return;
    }

    final savedExtraString = prefs.getString('lastIncomingCallExtra');
    String? savedSessionId;
    if (savedExtraString != null) {
      try {
        final extra = Map<String, dynamic>.from(jsonDecode(savedExtraString));
        savedSessionId = extra['callSessionId']?.toString();
      } catch (_) {}
    }

    final currentSessionId = activeCallSessionId ?? savedSessionId;
    if (eventSessionId != null &&
        eventSessionId.isNotEmpty &&
        currentSessionId != null &&
        currentSessionId.isNotEmpty &&
        eventSessionId != currentSessionId) {
      performanceLog(
        'CALL CANCEL IGNORED: stale session event=$eventSessionId current=$currentSessionId',
      );
      return;
    }

    stopPendingCallIceListener();

    if (savedExtraString != null) {
      try {
        final extra = Map<String, dynamic>.from(jsonDecode(savedExtraString));
        if (callerId == null || extra['callerId']?.toString() == callerId) {
          await prefs.remove('lastIncomingCallExtra');
        }
      } catch (_) {
        await prefs.remove('lastIncomingCallExtra');
      }
    }

    await prefs.remove('pendingAcceptedCall');
    await prefs.remove('pendingAcceptedConversation');
    final shownSessionId = prefs.getString('lastShownIncomingCallSessionId');
    if (eventSessionId == null ||
        eventSessionId.isEmpty ||
        shownSessionId == eventSessionId) {
      await prefs.remove('lastShownIncomingCallSessionId');
    }
    await clearAcceptedCallMarker();
    await clearRejectedCallMarker();
    await PipService.setCallActive(active: false, isVideo: false);
    await PipService.stopIncomingCallVibration();
    await PipService.stopCallForegroundService();
    await FlutterCallkitIncoming.endAllCalls();
  }

  static Future<void> showIncomingCall(RemoteMessage message) async {
    final data = message.data;

    if (data['type'] != 'incoming_call') return;

    final callId = _uuid.v4();
    final callerName = data['callerName'] ?? 'Freedom';
    final callerId = data['callerId'] ?? '';
    final withVideo = data['withVideo'] == 'true';
    final avatar = data['callerAvatar']?.toString() ?? '';
    final avatarUrl = ApiConfig.fileUrl(avatar);
    performanceLog('CALLKIT AVATAR: callerId=$callerId url=$avatarUrl');
    final callSessionId = data['callSessionId']?.toString();
    final callCreatedAtMs = int.tryParse(
      data['callCreatedAtMs']?.toString() ?? '',
    );
    final callTimeoutMs =
        int.tryParse(data['callTimeoutMs']?.toString() ?? '') ?? 30000;

    if (CallManager.instance.active) {
      final activeService = CallManager.instance.service;
      final activeSessionId = activeService?.callSessionId;
      final activeCallerId =
          activeService?.targetUserId?.toString() ??
          CallManager.instance.conversation?.userId?.toString();
      final sameCall =
          activeCallerId == callerId.toString() &&
          (activeSessionId == null ||
              activeSessionId.isEmpty ||
              activeSessionId == callSessionId);
      if (sameCall) {
        unawaited(
          acknowledgeIncomingCall(
            callerId: callerId.toString(),
            callSessionId: callSessionId,
          ),
        );
      }
      performanceLog('CALLKIT INCOMING IGNORED: active call already exists');
      return;
    }

    if (callCreatedAtMs != null) {
      final ageMs = DateTime.now().millisecondsSinceEpoch - callCreatedAtMs;
      if (ageMs > callTimeoutMs) {
        performanceLog(
          'CALLKIT INCOMING IGNORED: stale FCM callerId=$callerId ageMs=$ageMs timeoutMs=$callTimeoutMs',
        );
        await handleCallCancel({
          'callerId': callerId,
          'callSessionId': callSessionId,
        });
        return;
      }
    }

    if (callerId.toString().isEmpty) {
      performanceLog('CALLKIT INCOMING IGNORED: caller id is empty');
      return;
    }

    final prefs = await SharedPreferences.getInstance();

    unawaited(
      acknowledgeIncomingCall(
        callerId: callerId.toString(),
        callSessionId: callSessionId,
      ),
    );

    final lastShownSessionId = prefs.getString(
      'lastShownIncomingCallSessionId',
    );
    if (callSessionId != null &&
        callSessionId.isNotEmpty &&
        lastShownSessionId == callSessionId) {
      performanceLog(
        'CALLKIT INCOMING DUPLICATE IGNORED: session=$callSessionId',
      );
      return;
    }

    if (callerId.isNotEmpty) {
      final rejectedCallerId = prefs.getString('rejectedCallCallerId');
      if (rejectedCallerId == callerId) {
        await clearRejectedCallMarker();
      }
    }

    await prefs.setString(
      'lastIncomingCallExtra',
      jsonEncode({
        'callerId': callerId,
        'withVideo': withVideo,
        'callerName': callerName,
        'callerAvatar': avatar,
        'callSessionId': callSessionId,
      }),
    );

    performanceLog('LAST INCOMING CALL EXTRA SAVED');

    final params = CallKitParams(
      id: callId,
      nameCaller: callerName,
      appName: 'Freedom',
      avatar: avatarUrl,
      handle: callerId,
      type: withVideo ? 1 : 0,
      duration: 30000,
      textAccept: await notificationWord('accept'),
      textDecline: await notificationWord('decline'),
      extra: {
        'callerId': callerId,
        'withVideo': withVideo,
        'callerName': callerName,
        'callerAvatar': avatarUrl,
        'callSessionId': callSessionId,
      },
      missedCallNotification: NotificationParams(
        showNotification: true,
        isShowCallback: false,
        subtitle: await notificationWord('missed_call'),
        callbackText: await notificationWord('call_back'),
      ),
      android: AndroidParams(
        isCustomNotification: true,
        isShowFullLockedScreen: true,
        isImportant: true,
        isShowLogo: false,
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#000000',
        backgroundUrl: '',
        actionColor: '#4CAF50',
        incomingCallNotificationChannelName: await notificationWord(
          'incoming_calls',
        ),
        missedCallNotificationChannelName: await notificationWord(
          'missed_calls',
        ),
      ),
    );

    await FlutterCallkitIncoming.showCallkitIncoming(params);
    if (callSessionId != null && callSessionId.isNotEmpty) {
      await prefs.setString('lastShownIncomingCallSessionId', callSessionId);
    }
    await PipService.startIncomingCallVibration();
  }

  static Future<void> acknowledgeIncomingCall({
    required String callerId,
    required String? callSessionId,
  }) async {
    if (callerId.isEmpty || callSessionId == null || callSessionId.isEmpty) {
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final jwtToken = prefs.getString('token');
      if (jwtToken == null || jwtToken.isEmpty) return;

      final response = await http
          .post(
            Uri.parse(ApiConfig.api('/calls/incoming-received')),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $jwtToken',
            },
            body: jsonEncode({
              'callerId': callerId,
              'callSessionId': callSessionId,
            }),
          )
          .timeout(const Duration(seconds: 4));

      performanceLog(
        'INCOMING CALL DELIVERY ACK STATUS: ${response.statusCode} session=$callSessionId',
      );
    } catch (error) {
      performanceLog('INCOMING CALL DELIVERY ACK ERROR: $error');
    }
  }

  static Future<bool> isPendingIncomingCallAvailable(String callerId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jwtToken = prefs.getString('token');

      if (jwtToken == null || jwtToken.isEmpty) {
        performanceLog('PENDING CALL CHECK SKIPPED: jwt token empty');
        return false;
      }

      final response = await http
          .get(
            Uri.parse(ApiConfig.api('/pending-call/$callerId')),
            headers: {'Authorization': 'Bearer $jwtToken'},
          )
          .timeout(const Duration(seconds: 4));

      performanceLog('PENDING CALL PRECHECK STATUS: ${response.statusCode}');

      if (response.statusCode == 200) return true;

      // Only an authoritative "not found" response should suppress a fresh
      // high-priority FCM call. Android may wake with DNS/network still coming
      // online; treating that transient state as a cancelled call loses the
      // first call while the next one succeeds.
      if (response.statusCode == 404 || response.statusCode == 410) {
        return false;
      }

      performanceLog(
        'PENDING CALL PRECHECK INCONCLUSIVE: allowing fresh FCM status=${response.statusCode}',
      );
      return true;
    } catch (e) {
      performanceLog('PENDING CALL PRECHECK ERROR: $e');
      performanceLog('PENDING CALL PRECHECK INCONCLUSIVE: allowing fresh FCM');
      return true;
    }
  }

  static Future<bool> sendTokenToServer({String? fcmToken}) async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final jwtToken = prefs.getString('token');
      final tokenToSend = fcmToken ?? await getToken();

      if (jwtToken == null || jwtToken.isEmpty) {
        performanceLog('FCM SEND SKIPPED: jwt token empty');
        return false;
      }

      if (tokenToSend == null || tokenToSend.isEmpty) {
        performanceLog('FCM SEND SKIPPED: fcm token empty');
        return true;
      }

      final response = await appHttpClient.post(
        Uri.parse(ApiConfig.api('/users/fcm-token')),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $jwtToken',
        },
        body: jsonEncode({'token': tokenToSend, 'platform': 'android'}),
      );

      performanceLog('FCM TOKEN SEND STATUS: ${response.statusCode}');
      performanceLog('FCM TOKEN SEND BODY: ${response.body}');

      if (SessionService.isUnauthorizedStatus(response.statusCode)) {
        await SessionService.expireSession();
        return false;
      }

      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      performanceLog('FCM TOKEN SEND ERROR: $e');
      return true;
    }
  }

  static Future<void> ensureReliableCallDelivery() async {
    if (!Platform.isAndroid) return;

    try {
      final ignoring =
          await _nativeChannel.invokeMethod<bool>(
            'isIgnoringBatteryOptimizations',
          ) ??
          false;
      if (ignoring) return;

      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final lastPrompt = prefs.getInt('batteryOptimizationPromptAt') ?? 0;
      if (now - lastPrompt < batteryOptimizationPromptIntervalMs) return;

      await prefs.setInt('batteryOptimizationPromptAt', now);
      performanceLog('REQUESTING BATTERY OPTIMIZATION EXEMPTION FOR CALLS');
      await _nativeChannel.invokeMethod<bool>(
        'requestIgnoreBatteryOptimizations',
      );
    } catch (e) {
      performanceLog('BATTERY OPTIMIZATION CHECK ERROR: $e');
    }
  }

  static Future<bool> deleteTokenFromServer() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final jwtToken = prefs.getString('token');
      final fcmToken = await getToken();

      if (jwtToken == null || jwtToken.isEmpty) {
        performanceLog('FCM DELETE SKIPPED: jwt token empty');
        return false;
      }

      if (fcmToken == null || fcmToken.isEmpty) {
        performanceLog('FCM DELETE SKIPPED: fcm token empty');
        return true;
      }

      final request = http.Request(
        'DELETE',
        Uri.parse(ApiConfig.api('/users/fcm-token')),
      );
      request.headers.addAll({
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $jwtToken',
      });
      request.body = jsonEncode({'token': fcmToken});

      final response = await request.send();
      final body = await response.stream.bytesToString();

      performanceLog('FCM TOKEN DELETE STATUS: ${response.statusCode}');
      performanceLog('FCM TOKEN DELETE BODY: $body');

      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      performanceLog('FCM TOKEN DELETE ERROR: $e');
      return false;
    }
  }

  static Future<void> deleteLocalToken() async {
    try {
      await _messaging.deleteToken();
      performanceLog('FCM LOCAL TOKEN DELETED');
    } catch (e) {
      performanceLog('FCM LOCAL TOKEN DELETE ERROR: $e');
    }
  }

  static Future<bool> hasLocalSession() async {
    final prefs = await SharedPreferences.getInstance();
    final jwtToken = prefs.getString('token');
    return jwtToken != null && jwtToken.isNotEmpty;
  }
}
