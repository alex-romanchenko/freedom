import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config/api_config.dart';
import 'localization/app_localizations.dart';
import 'models/conversation_model.dart';
import 'screens/auth_screen.dart';
import 'screens/call_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/chat_list_screen.dart';
import 'screens/feed_screen.dart';
import 'screens/friends_screen.dart';
import 'screens/music_library_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/splash_screen.dart';
import 'services/bottom_nav_visibility_service.dart';
import 'services/call_manager.dart';
import 'services/chat_service.dart';
import 'services/friend_service.dart';
import 'services/full_screen_call_permission_service.dart';
import 'services/navigation_service.dart';
import 'services/main_tab_navigation_service.dart';
import 'services/notification_service.dart';
import 'services/pip_service.dart';
import 'services/push_service.dart';
import 'services/session_service.dart';
import 'services/shared_content_service.dart';
import 'services/socket_service.dart';
import 'services/system_ui_service.dart';
import 'services/user_session_service.dart';
import 'theme/app_colors.dart';
import 'theme/chat_background_controller.dart';
import 'theme/app_theme_controller.dart';
import 'utils/identity_colors.dart';
import 'widgets/cached_media.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Future.wait([
    JustAudioBackground.init(
      androidNotificationChannelId: 'freedom_audio_playback',
      androidNotificationChannelName: 'Freedom audio',
      androidNotificationIcon: 'drawable/ic_stat_freedom',
      androidNotificationOngoing: true,
    ),
    Firebase.initializeApp(),
    AppLanguage.instance.load(),
    AppThemeController.instance.load(),
    ChatBackgroundController.instance.load(),
  ]);
  PushService.registerBackgroundHandler();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemUiService.applyTheme(isDark: AppThemeController.instance.darkMode);

  PipService.init();

  runApp(const FreedomApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    SystemUiService.applyTheme(isDark: AppThemeController.instance.darkMode);
    unawaited(_initializeDeferredServices());
  });
}

Future<void> _initializeDeferredServices() async {
  try {
    await Future.wait([
      PushService.init(),
      SharedContentService.instance.initialize(),
    ]);
  } catch (error, stackTrace) {
    debugPrint('DEFERRED APP INITIALIZATION ERROR: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
}

class FreedomApp extends StatefulWidget {
  const FreedomApp({super.key});

  @override
  State<FreedomApp> createState() => _FreedomAppState();
}

class _FreedomAppState extends State<FreedomApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;

    void restoreSystemUi() {
      SystemUiService.applyTheme(isDark: AppThemeController.instance.darkMode);
    }

    restoreSystemUi();
    WidgetsBinding.instance.addPostFrameCallback((_) => restoreSystemUi());
    Future<void>.delayed(const Duration(milliseconds: 180), restoreSystemUi);
  }

  @override
  Widget build(BuildContext context) {
    return AppThemeScope(
      notifier: AppThemeController.instance,
      child: AppLanguageScope(
        notifier: AppLanguage.instance,
        child: ListenableBuilder(
          listenable: AppThemeController.instance,
          builder: (context, _) => MaterialApp(
            navigatorKey: rootNavigatorKey,
            title: 'Freedom',
            debugShowCheckedModeBanner: false,
            builder: (context, child) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              SchedulerBinding.instance.addPostFrameCallback((_) {
                SystemUiService.applyTheme(isDark: isDark);
              });
              return ValueListenableBuilder<int>(
                valueListenable: SystemUiService.overlayRevision,
                child: child ?? const SizedBox.shrink(),
                builder: (context, _, appChild) =>
                    AnnotatedRegion<SystemUiOverlayStyle>(
                      value: SystemUiService.activeStyle(isDark: isDark),
                      child: appChild!,
                    ),
              );
            },
            themeMode: AppThemeController.instance.darkMode
                ? ThemeMode.dark
                : ThemeMode.light,
            theme: ThemeData(
              useMaterial3: true,
              scaffoldBackgroundColor: AppColors.pageBackground,
              colorScheme: ColorScheme.fromSeed(
                seedColor: AppColors.primary,
                primary: AppColors.primary,
                secondary: AppColors.online,
                surface: Colors.white,
              ),
              appBarTheme: AppBarTheme(
                backgroundColor: Colors.white.withValues(alpha: 0.88),
                foregroundColor: AppColors.text,
                surfaceTintColor: Colors.white.withValues(alpha: 0),
                elevation: 0,
              ),
              bottomNavigationBarTheme: const BottomNavigationBarThemeData(
                backgroundColor: Colors.white,
                selectedItemColor: AppColors.primary,
                unselectedItemColor: AppColors.muted,
                elevation: 0,
                type: BottomNavigationBarType.fixed,
              ),
              cardTheme: const CardThemeData(
                color: AppColors.surfaceSoft,
                surfaceTintColor: Colors.transparent,
              ),
              elevatedButtonTheme: ElevatedButtonThemeData(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.surfaceSoft,
                  foregroundColor: AppColors.primary,
                  elevation: 1,
                ),
              ),
            ),
            darkTheme: ThemeData(
              useMaterial3: true,
              brightness: Brightness.dark,
              scaffoldBackgroundColor: const Color(0xff000000),
              colorScheme: const ColorScheme.dark(
                primary: Color(0xff60a5fa),
                secondary: AppColors.online,
                surface: Color(0xff121212),
                onSurface: Color(0xfffafafa),
                outline: Color(0xff292929),
              ),
              appBarTheme: const AppBarTheme(
                backgroundColor: Color(0xee121212),
                foregroundColor: Color(0xfffafafa),
                surfaceTintColor: Colors.transparent,
                elevation: 0,
              ),
              bottomNavigationBarTheme: const BottomNavigationBarThemeData(
                backgroundColor: Color(0xff121212),
                selectedItemColor: Color(0xff60a5fa),
                unselectedItemColor: Color(0xffd1d1d1),
                elevation: 0,
                type: BottomNavigationBarType.fixed,
              ),
            ),
            home: const SplashScreen(),
          ),
        ),
      ),
    );
  }
}

class MainTabsScreen extends StatefulWidget {
  final int initialIndex;
  final bool protectInitialCallHandoff;
  final bool requestFullScreenPermissionAfterLogin;

  const MainTabsScreen({
    super.key,
    this.initialIndex = 0,
    this.protectInitialCallHandoff = false,
    this.requestFullScreenPermissionAfterLogin = false,
  });

  @override
  State<MainTabsScreen> createState() => _MainTabsScreenState();
}

class _MainTabsScreenState extends State<MainTabsScreen>
    with WidgetsBindingObserver {
  late int currentIndex;
  String avatar = '';
  String avatarIdentity = 'current-user';
  int chatBadgeCount = 0;
  int friendBadgeCount = 0;
  int notificationBadgeCount = 0;
  int profileTabBadgeCount = 0;
  int profileBadgeAcknowledgedUnreadCount = 0;
  String profileBadgePreferenceKey = 'profile_badge_acknowledged';
  Future<void>? profileBadgeStateFuture;
  final ValueNotifier<int> notificationBadgeNotifier = ValueNotifier<int>(0);
  bool openingPendingMessage = false;
  bool bottomNavVisible = true;

  bool openingPendingCall = false;
  bool callManagerListenerAttached = false;
  bool bottomNavUpdateQueued = false;
  late bool hidingInitialCallHandoff;

  final socket = SocketService.instance;
  final callManager = CallManager.instance;

  final ValueNotifier<Offset> miniCallOffsetNotifier = ValueNotifier(
    const Offset(18, 90),
  );

  final List<GlobalKey<NavigatorState>> navigatorKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];
  late final ValueNotifier<int> activeTabNotifier;
  late final Set<int> initializedTabs;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    currentIndex = widget.initialIndex;
    activeTabNotifier = ValueNotifier<int>(currentIndex);
    initializedTabs = <int>{currentIndex};
    hidingInitialCallHandoff = widget.protectInitialCallHandoff;
    bottomNavVisible = BottomNavVisibilityService.visible.value;
    BottomNavVisibilityService.visible.addListener(handleBottomNavVisibility);
    UserSessionService.avatar.addListener(handleSessionAvatarChanged);

    loadAvatar();
    loadBadgeCounts();
    listenIncomingCalls();
    listenBadgeEvents();

    if (widget.requestFullScreenPermissionAfterLogin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          FullScreenCallPermissionService.promptAfterLogin(context);
        }
      });
    }

    callManager.addListener(_onCallManagerChanged);
    callManagerListenerAttached = true;
    PipService.onOpenActiveCall = openActiveCallFromNotification;
    PushService.onMessageNavigationRequested = checkAndOpenPendingMessage;
    PushService.onAcceptedCallReady = checkAndOpenPendingAcceptedCall;
    if (PipService.takePendingOpenActiveCall()) {
      openActiveCallFromNotification();
    }
    SessionService.authExpiredSignal.addListener(handleAuthExpired);
    MainTabNavigationService.bind(changeTab);
    MainTabNavigationService.bindMessageOpener(openAudioMessageInChat);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      // A Flutter process can also be started by FCM while Android remains
      // locked/backgrounded. Only the resumed lifecycle means the user is
      // actually online.
      socket.setAppForeground(
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      );
      checkAndOpenPendingAcceptedCall(isInitialCheck: true);
      checkAndOpenPendingMessage();
    });
  }

  void _onCallManagerChanged() {
    if (mounted) setState(() {});
  }

  void handleBottomNavVisibility() {
    if (!mounted) return;

    void applyVisibility() {
      bottomNavUpdateQueued = false;
      if (!mounted) return;
      setState(() {
        bottomNavVisible = BottomNavVisibilityService.visible.value;
      });
    }

    final phase = WidgetsBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      applyVisibility();
      return;
    }

    if (bottomNavUpdateQueued) return;
    bottomNavUpdateQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => applyVisibility());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    socket.off('incomingCall');
    unlistenBadgeEvents();
    BottomNavVisibilityService.visible.removeListener(
      handleBottomNavVisibility,
    );
    UserSessionService.avatar.removeListener(handleSessionAvatarChanged);
    BottomNavVisibilityService.reset();

    if (callManagerListenerAttached) {
      callManager.removeListener(_onCallManagerChanged);
    }
    if (PipService.onOpenActiveCall == openActiveCallFromNotification) {
      PipService.onOpenActiveCall = null;
    }
    if (PushService.onMessageNavigationRequested ==
        checkAndOpenPendingMessage) {
      PushService.onMessageNavigationRequested = null;
    }
    if (PushService.onAcceptedCallReady == checkAndOpenPendingAcceptedCall) {
      PushService.onAcceptedCallReady = null;
    }
    SessionService.authExpiredSignal.removeListener(handleAuthExpired);
    MainTabNavigationService.unbind();

    activeTabNotifier.dispose();
    notificationBadgeNotifier.dispose();
    miniCallOffsetNotifier.dispose();

    super.dispose();
  }

  void handleAuthExpired() {
    if (!mounted) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthScreen()),
        (_) => false,
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    debugPrint('APP LIFECYCLE STATE: $state');

    if (state == AppLifecycleState.resumed) {
      // A prior exit confirmation must never survive leaving the task.
      FeedScreen.resetRootBackConfirmation();
      socket.setAppForeground(true);
      unawaited(loadBadgeCounts());
      Future.delayed(const Duration(milliseconds: 900), () async {
        await checkAndOpenPendingAcceptedCall();
        await checkAndOpenPendingMessage();
        await openActiveCallFromNotification();
      });
      return;
    }

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      socket.setAppForeground(false);
    }
  }

  Future<void> checkAndOpenPendingMessage() async {
    if (!mounted || openingPendingMessage) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final conversationId = int.tryParse(
      prefs.getString('pendingMessageConversationId') ?? '',
    );
    final callerId = prefs.getString('pendingMessageCallerId');
    if (conversationId == null && (callerId == null || callerId.isEmpty)) {
      return;
    }

    openingPendingMessage = true;
    try {
      final conversations = await ChatService().getConversations();
      final conversation = conversations.where((item) {
        if (conversationId != null && item.id == conversationId) return true;
        return callerId != null && item.userId?.toString() == callerId;
      });
      if (conversation.isEmpty || !mounted) return;

      // On a cold start the chats tab has not been built yet. Updating only
      // `currentIndex` leaves buildTabNavigator() returning an empty widget.
      // The normal tab path also adds it to `initializedTabs`, after which its
      // nested Navigator can safely receive the ChatScreen route.
      changeTab(1);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;

      final chatNavigator = navigatorKeys[1].currentState;
      if (chatNavigator == null) return;

      await prefs.remove('pendingMessageConversationId');
      await prefs.remove('pendingMessageCallerId');
      // Opening a chat from a push is the same as opening it normally: mark
      // the conversation read before navigation so badges stay in sync even
      // if the screen is opened while the app is resuming.
      if (!conversation.first.messageRequest) {
        await PushService.markConversationReadFromNotification({
          'conversationId': conversation.first.id.toString(),
        });
      }
      await PushService.cancelMessageNotification(conversation.first.id);
      chatNavigator.popUntil((route) => route.isFirst);
      BottomNavVisibilityService.hide();
      final chatRoute = chatNavigator.push(
        ChatScreen.route(
          conversation: conversation.first,
          onMessagesRead: () {
            loadBadgeCounts();
          },
        ),
      );
      // On a cold start ChatListScreen may finish initializing only after the
      // route is pushed and call `show()`. Hide the main navigation after that
      // frame too, otherwise it covers ChatScreen's message input.
      await WidgetsBinding.instance.endOfFrame;
      BottomNavVisibilityService.hide();
      // ChatListScreen may finish a delayed initialization after the first
      // frame and show the app navigation again. Keep it hidden while this
      // push-opened chat route is active so it cannot cover the chat input.
      Future<void>.delayed(const Duration(milliseconds: 450), () {
        if (mounted && openingPendingMessage) {
          BottomNavVisibilityService.hide();
        }
      });
      await chatRoute;
      if (mounted) BottomNavVisibilityService.show();
    } catch (error) {
      debugPrint('OPEN PUSH MESSAGE ERROR: $error');
    } finally {
      openingPendingMessage = false;
    }
  }

  Future<void> openAudioMessageInChat({
    required int conversationId,
    required int messageId,
    required DateTime createdAt,
  }) async {
    if (!mounted) return;
    if (currentIndex != 1) changeTab(1);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    try {
      final conversations = await ChatService().getConversations();
      final conversation = conversations.where(
        (item) => item.id == conversationId,
      );
      if (conversation.isEmpty || !mounted) return;

      final chatNavigator = navigatorKeys[1].currentState;
      if (chatNavigator == null) return;
      chatNavigator.popUntil((route) => route.isFirst);
      BottomNavVisibilityService.hide();
      await chatNavigator.push(
        ChatScreen.route(
          conversation: conversation.first,
          initialMessageId: messageId,
          initialMessageCreatedAt: createdAt,
          onMessagesRead: loadBadgeCounts,
        ),
      );
    } catch (error) {
      debugPrint('OPEN AUDIO MESSAGE IN CHAT ERROR: $error');
    }
  }

  Future<void> checkAndOpenPendingAcceptedCall({
    bool isInitialCheck = false,
  }) async {
    if (!mounted) return;

    final lifecycleState = WidgetsBinding.instance.lifecycleState;

    if (lifecycleState != AppLifecycleState.resumed) {
      debugPrint('CHECK PENDING CALL SKIPPED: app not resumed');
      if (isInitialCheck && hidingInitialCallHandoff && mounted) {
        setState(() {
          hidingInitialCallHandoff = false;
        });
      }
      return;
    }

    try {
      await PushService.checkAcceptedCallOnLaunch();

      await Future.delayed(const Duration(milliseconds: 300));

      final openedCall = await openPendingAcceptedCall();
      if (openedCall) {
        await Future.delayed(const Duration(milliseconds: 450));
      }
    } catch (e, st) {
      debugPrint('CHECK AND OPEN PENDING CALL ERROR: $e');
      debugPrint('$st');
    } finally {
      if (isInitialCheck && hidingInitialCallHandoff && mounted) {
        setState(() {
          hidingInitialCallHandoff = false;
        });
      }
    }
  }

  Future<bool> openPendingAcceptedCall() async {
    if (openingPendingCall) {
      debugPrint('OPEN PENDING CALL SKIPPED: already opening');
      return false;
    }

    final lifecycleState = WidgetsBinding.instance.lifecycleState;

    if (lifecycleState != AppLifecycleState.resumed) {
      debugPrint('OPEN PENDING CALL SKIPPED: app not resumed');
      return false;
    }

    openingPendingCall = true;

    try {
      final prefs = await SharedPreferences.getInstance();

      final callDataString = prefs.getString('pendingAcceptedCall');
      final conversationString = prefs.getString('pendingAcceptedConversation');

      debugPrint('PENDING ACCEPTED CALL EXISTS: ${callDataString != null}');
      debugPrint(
        'PENDING ACCEPTED CONVERSATION EXISTS: ${conversationString != null}',
      );

      if (callDataString == null || conversationString == null) {
        return false;
      }

      final callData = Map<String, dynamic>.from(jsonDecode(callDataString));
      final isVideo = callData['withVideo'] == true;
      final conversationData = Map<String, dynamic>.from(
        jsonDecode(conversationString),
      );

      final conversation = ConversationModel(
        id: conversationData['id'] ?? 0,
        userId: conversationData['userId'],
        displayName: conversationData['displayName'],
        username: conversationData['username'],
        avatar: conversationData['avatar'],
        lastMessageText: conversationData['lastMessageText'],
        unreadCount: conversationData['unreadCount'] ?? 0,
        type: conversationData['type'],
      );

      await prefs.remove('pendingAcceptedCall');
      await prefs.remove('pendingAcceptedConversation');

      if (!mounted) return false;

      debugPrint('OPENING CALL SCREEN FROM PENDING ACCEPT');
      debugPrint(
        'OPENING PENDING CALL: withVideo=${callData['withVideo']} isVideo=$isVideo',
      );

      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => CallScreen(
            conversation: conversation,
            isVideo: isVideo,
            incomingCallData: callData,
          ),
        ),
      );
      return true;
    } catch (e, st) {
      debugPrint('OPEN PENDING CALL ERROR: $e');
      debugPrint('$st');
      return false;
    } finally {
      openingPendingCall = false;
    }
  }

  void listenIncomingCalls() {
    socket.on('incomingCall', (data) async {
      if (!mounted || data == null) return;

      final callData = Map<String, dynamic>.from(data);
      final callerId = callData['from']?.toString();

      if (callerId == null || callerId.isEmpty) {
        debugPrint('SOCKET INCOMING CALL IGNORED: callerId empty');
        return;
      }

      debugPrint(
        'SOCKET INCOMING CALL RECEIVED, WAITING FOR CALLKIT PUSH: callerId=$callerId',
      );
    });
  }

  Future<bool> shouldIgnoreIncomingSocketCall(String callerId) async {
    if (callManager.active &&
        callManager.conversation?.userId?.toString() == callerId) {
      return true;
    }

    final prefs = await SharedPreferences.getInstance();

    final pendingAcceptedCall = prefs.getString('pendingAcceptedCall');
    if (pendingAcceptedCall != null) {
      try {
        final data = Map<String, dynamic>.from(jsonDecode(pendingAcceptedCall));
        if (data['from']?.toString() == callerId) {
          return true;
        }
      } catch (e) {
        debugPrint('PENDING ACCEPTED CALL PARSE ERROR: $e');
      }
    }

    final lastIncomingCallExtra = prefs.getString('lastIncomingCallExtra');
    if (lastIncomingCallExtra != null) {
      try {
        final data = Map<String, dynamic>.from(
          jsonDecode(lastIncomingCallExtra),
        );
        if (data['callerId']?.toString() == callerId) {
          return true;
        }
      } catch (e) {
        debugPrint('LAST INCOMING CALL EXTRA PARSE ERROR: $e');
      }
    }

    if (await PushService.isRecentlyRejectedCaller(callerId)) {
      return true;
    }

    return PushService.isRecentlyAcceptedCaller(callerId);
  }

  Future<void> loadAvatar() async {
    await UserSessionService.loadAvatar();
    final prefs = await SharedPreferences.getInstance();
    avatarIdentity =
        prefs.getString('username') ??
        prefs.getString('userId') ??
        avatarIdentity;
    handleSessionAvatarChanged();
  }

  void handleSessionAvatarChanged() {
    if (!mounted) return;
    setState(() {
      avatar = UserSessionService.avatar.value;
    });
  }

  Future<void> loadBadgeCounts() async {
    try {
      await ensureProfileBadgeStateLoaded();
      final results = await Future.wait([
        ChatService().getConversations(),
        FriendService().getIncomingRequests(),
        NotificationService().getUnreadCount(),
      ]);

      final conversations = results[0] as List<ConversationModel>;
      final requests = results[1] as List;
      final unreadNotifications = results[2] as int;
      var acknowledgedCount = profileBadgeAcknowledgedUnreadCount;

      if (currentIndex == 4) {
        acknowledgedCount = unreadNotifications;
      } else if (unreadNotifications < acknowledgedCount) {
        acknowledgedCount = unreadNotifications;
      }

      final profileBadgeCount = currentIndex == 4
          ? 0
          : unreadNotifications > acknowledgedCount
          ? unreadNotifications - acknowledgedCount
          : 0;
      final acknowledgementChanged =
          acknowledgedCount != profileBadgeAcknowledgedUnreadCount;

      // Reconcile notifications after returning to the app. This also clears
      // a system push that was read from another logged-in device.
      for (final conversation in conversations) {
        if (conversation.unreadCount == 0) {
          unawaited(PushService.cancelMessageNotification(conversation.id));
        }
      }

      if (!mounted) return;

      setState(() {
        chatBadgeCount = conversations.fold<int>(
          0,
          (sum, item) => sum + item.unreadCount,
        );
        friendBadgeCount = requests
            .where((item) => item.seenByFollowing == false)
            .length;
        notificationBadgeCount = unreadNotifications;
        profileTabBadgeCount = profileBadgeCount;
        profileBadgeAcknowledgedUnreadCount = acknowledgedCount;
      });
      notificationBadgeNotifier.value = unreadNotifications;
      if (acknowledgementChanged) {
        unawaited(persistProfileBadgeAcknowledgement());
      }
    } catch (e) {
      debugPrint('LOAD BADGE COUNTS ERROR: $e');
    }
  }

  Future<void> ensureProfileBadgeStateLoaded() {
    return profileBadgeStateFuture ??= () async {
      final prefs = await SharedPreferences.getInstance();
      final userId = prefs.getString('userId') ?? 'current';
      profileBadgePreferenceKey = 'profile_badge_acknowledged_$userId';
      profileBadgeAcknowledgedUnreadCount =
          prefs.getInt(profileBadgePreferenceKey) ?? 0;
    }();
  }

  Future<void> persistProfileBadgeAcknowledgement() async {
    await ensureProfileBadgeStateLoaded();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      profileBadgePreferenceKey,
      profileBadgeAcknowledgedUnreadCount,
    );
  }

  Future<void> acknowledgeProfileTabBadge() async {
    await ensureProfileBadgeStateLoaded();
    if (!mounted) return;

    setState(() {
      profileTabBadgeCount = 0;
      profileBadgeAcknowledgedUnreadCount = notificationBadgeCount;
    });
    await persistProfileBadgeAcknowledgement();
  }

  void listenBadgeEvents() {
    socket.connect().then((_) {
      socket.listen('newMessage', handleBadgeEvent);
      socket.listen('messageRequestResolved', handleBadgeEvent);
      socket.listen('messagesRead', handleMessagesReadEvent);
      socket.listen('newLike', handleBadgeEvent);
      socket.listen('newComment', handleBadgeEvent);
      socket.listen('newFriendRequest', handleBadgeEvent);
      socket.listen('newPost', handleBadgeEvent);
      socket.listen('newFriendRequestAccepted', handleBadgeEvent);
      socket.listen('groupAdded', handleBadgeEvent);
      socket.listen('groupRemoved', handleBadgeEvent);
    });
  }

  void unlistenBadgeEvents() {
    socket.unlisten('newMessage', handleBadgeEvent);
    socket.unlisten('messageRequestResolved', handleBadgeEvent);
    socket.unlisten('messagesRead', handleMessagesReadEvent);
    socket.unlisten('newLike', handleBadgeEvent);
    socket.unlisten('newComment', handleBadgeEvent);
    socket.unlisten('newFriendRequest', handleBadgeEvent);
    socket.unlisten('newPost', handleBadgeEvent);
    socket.unlisten('newFriendRequestAccepted', handleBadgeEvent);
    socket.unlisten('groupAdded', handleBadgeEvent);
    socket.unlisten('groupRemoved', handleBadgeEvent);
  }

  void handleBadgeEvent(dynamic _) {
    loadBadgeCounts();
  }

  void handleMessagesReadEvent(dynamic data) {
    handleBadgeEvent(data);
    if (data is Map && data['conversationId'] != null) {
      unawaited(PushService.cancelMessageNotification(data['conversationId']));
    }
  }

  Widget tabIconWithBadge({required IconData icon, required int count}) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        if (count > 0)
          Positioned(
            right: -8,
            top: -6,
            child: Container(
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: const BoxDecoration(
                color: Colors.red,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  count > 99 ? '99+' : '$count',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget buildTabNavigator({required int index, required Widget child}) {
    if (!initializedTabs.contains(index)) return const SizedBox.shrink();

    return Offstage(
      offstage: currentIndex != index,
      child: TickerMode(
        enabled: currentIndex == index,
        child: Navigator(
          key: navigatorKeys[index],
          onGenerateRoute: (_) {
            return MaterialPageRoute(builder: (_) => child);
          },
        ),
      ),
    );
  }

  Widget profileTabIcon({required bool active}) {
    final avatarUrl = ApiConfig.fileUrl(avatar);

    return SizedBox(
      width: 28,
      height: 28,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: IdentityColors.avatarBackground(avatarIdentity),
            foregroundColor: IdentityColors.avatarForeground,
            backgroundImage: cachedImageProvider(avatarUrl),
            child: avatarUrl.isEmpty
                ? const Icon(
                    Icons.person,
                    size: 15,
                    color: IdentityColors.avatarForeground,
                  )
                : null,
          ),
          if (active)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.primary, width: 2),
                ),
              ),
            ),
          if (profileTabBadgeCount > 0)
            Positioned(
              right: -8,
              top: -6,
              child: Container(
                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: const BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    profileTabBadgeCount > 99 ? '99+' : '$profileTabBadgeCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<bool> onWillPop() async {
    // Back must behave like Android Home while a call is in progress. The
    // native task is merely backgrounded, so the WebRTC connection and the
    // foreground service remain alive for both audio and video calls.
    if (CallManager.instance.active) {
      CallManager.instance.minimize();
      await PipService.moveTaskToBack();
      return false;
    }

    final currentNavigator = navigatorKeys[currentIndex].currentState;

    // Detail screens keep their natural navigation chain: group settings →
    // group info → chat → chat list, etc. The Feed redirect applies only
    // after the active primary tab is already at its root.
    if (currentNavigator != null && currentNavigator.canPop()) {
      // `pop()` removes the route directly and can bypass a child PopScope.
      // `maybePop()` lets screens such as ChatScreen consume Back first (for
      // example, to collapse the full-screen GIF search or close its picker).
      await currentNavigator.maybePop();
      return false;
    }

    // Let a child route handle Back before changing keyboard focus. ChatScreen
    // needs to distinguish full-screen GIF search with an open keyboard from
    // the same search after the keyboard has already been dismissed.
    FocusManager.instance.primaryFocus?.unfocus();

    if (currentIndex != 0) {
      // The root of any primary tab returns to the Feed.
      changeTab(0);
      return false;
    }

    if (await FeedScreen.handleRootBack()) {
      return false;
    }

    return true;
  }

  void changeTab(int index) {
    if (index == 3) {
      showMusicLibraryPlayer(context, initialSize: 1);
      return;
    }
    if (index == currentIndex) {
      if (index == 1) {
        ChatListScreen.resetSearch();
      }
      navigatorKeys[index].currentState?.popUntil((route) => route.isFirst);
      return;
    }

    // Each primary tab is a fresh destination, not a return to a nested page.
    navigatorKeys[currentIndex].currentState?.popUntil(
      (route) => route.isFirst,
    );

    if (currentIndex == 2 && index != 2) {
      FriendsScreen.resetSearch();
    }
    if (currentIndex == 1 && index != 1) {
      ChatListScreen.resetSearch();
    }

    setState(() {
      currentIndex = index;
      initializedTabs.add(index);
      activeTabNotifier.value = index;
      if (index == 4) profileTabBadgeCount = 0;
    });

    if (index == 4) {
      unawaited(acknowledgeProfileTabBadge());
    }

    if (index == 1 || index == 2 || index == 4) {
      Future.delayed(const Duration(milliseconds: 450), loadBadgeCounts);
    }
  }

  void openMinimizedCall() {
    final conversation = callManager.conversation;

    if (conversation == null) return;

    callManager.maximize();

    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CallScreen(
          conversation: conversation,
          isVideo: callManager.isVideo,
        ),
      ),
    );
  }

  Future<void> openActiveCallFromNotification() async {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !callManager.active) return;
      if (callManager.callScreenVisible) return;

      openMinimizedCall();
    });
  }

  Widget buildMiniCallOverlay() {
    if (!callManager.active || !callManager.minimized) {
      return const SizedBox.shrink();
    }

    final conversation = callManager.conversation;
    final service = callManager.service;

    if (conversation == null || service == null) {
      return const SizedBox.shrink();
    }

    final title = conversation.displayName ?? conversation.username ?? 'User';

    final screenSize = MediaQuery.of(context).size;
    final width = callManager.isVideo ? 150.0 : screenSize.width - 32;
    final height = callManager.isVideo ? 210.0 : 58.0;

    final rawMaxX = screenSize.width - width - 8;
    final rawMaxY = screenSize.height - height - 90;

    final maxX = rawMaxX < 8.0 ? 8.0 : rawMaxX;
    final maxY = rawMaxY < 40.0 ? 40.0 : rawMaxY;

    return ValueListenableBuilder<Offset>(
      valueListenable: miniCallOffsetNotifier,
      builder: (context, miniCallOffset, child) {
        final safeOffset = Offset(
          miniCallOffset.dx.clamp(8.0, maxX),
          miniCallOffset.dy.clamp(40.0, maxY),
        );

        return Positioned(
          left: safeOffset.dx,
          top: safeOffset.dy,
          child: GestureDetector(
            onTap: openMinimizedCall,
            onPanUpdate: (details) {
              final next = safeOffset + details.delta;

              miniCallOffsetNotifier.value = Offset(
                next.dx.clamp(8.0, maxX),
                next.dy.clamp(40.0, maxY),
              );
            },
            child: Material(
              color: Colors.transparent,
              child: callManager.isVideo
                  ? Container(
                      width: width,
                      height: height,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.35),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: RTCVideoView(
                              service.remoteRenderer,
                              mirror: false,
                              objectFit: RTCVideoViewObjectFit
                                  .RTCVideoViewObjectFitCover,
                            ),
                          ),
                          Positioned(
                            left: 8,
                            right: 8,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                callManager.time,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Container(
                      width: width,
                      height: height,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xff111827),
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.call, color: Colors.green, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            callManager.time,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPipLike = PipService.isInPip;

    if (isPipLike &&
        callManager.active &&
        callManager.isVideo &&
        callManager.service != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: RTCVideoView(
          callManager.service!.remoteRenderer,
          mirror: false,
          objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        ),
      );
    }

    if (hidingInitialCallHandoff) {
      return const Scaffold(backgroundColor: Colors.black);
    }

    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final navBottomPadding = bottomInset;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bottomNavSurface = isDark
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: .055),
            theme.colorScheme.surface,
          )
        : theme.colorScheme.surface;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        final shouldPop = await onWillPop();

        if (shouldPop) {
          // Leaving the app must preserve Flutter's navigation tree. Finishing
          // the activity here makes Android restore a route without its Back
          // handler when the user opens the app again.
          await PipService.moveTaskToBack();
        }
      },
      child: Scaffold(
        extendBody: true,
        body: Stack(
          children: [
            buildTabNavigator(index: 0, child: const FeedScreen()),
            buildTabNavigator(
              index: 1,
              child: ChatListScreen(
                onUnreadChanged: loadBadgeCounts,
                onBack: () => changeTab(0),
              ),
            ),
            buildTabNavigator(index: 2, child: const FriendsScreen()),
            buildTabNavigator(
              index: 4,
              child: ProfileScreen(
                notificationCount: notificationBadgeCount,
                notificationCountListenable: notificationBadgeNotifier,
                onNotificationsRead: () {
                  if (!mounted) return;
                  setState(() {
                    notificationBadgeCount = 0;
                    profileTabBadgeCount = 0;
                    profileBadgeAcknowledgedUnreadCount = 0;
                  });
                  notificationBadgeNotifier.value = 0;
                  unawaited(persistProfileBadgeAcknowledgement());
                },
                onUnreadChanged: loadBadgeCounts,
              ),
            ),
            if (bottomNavVisible)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 138,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: Theme.of(context).brightness == Brightness.dark
                            ? const [
                                Color(0x00000000),
                                Color(0x20000000),
                                Color(0x70000000),
                                Color(0xFF000000),
                              ]
                            : const [
                                Color(0x00FFFFFF),
                                Color(0x2FFFFFFF),
                                Color(0x88FFFFFF),
                                Color(0xFFFFFFFF),
                              ],
                        stops: const [0, 0.34, 0.72, 1],
                      ),
                    ),
                  ),
                ),
              ),
            buildMiniCallOverlay(),
          ],
        ),
        bottomNavigationBar: bottomNavVisible
            ? MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(4, 0, 4, navBottomPadding),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: bottomNavSurface,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.13)
                                : const Color(0x160f172a),
                            width: isDark ? .65 : 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? .52 : .13,
                              ),
                              blurRadius: isDark ? 18 : 14,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(28),
                          child: BottomNavigationBar(
                            currentIndex: currentIndex,
                            type: BottomNavigationBarType.fixed,
                            showSelectedLabels: true,
                            showUnselectedLabels: true,
                            selectedFontSize: 11.5,
                            unselectedFontSize: 11.5,
                            selectedLabelStyle: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 11.5,
                            ),
                            unselectedLabelStyle: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 11.5,
                            ),
                            selectedItemColor: isDark
                                ? Colors.white
                                : AppColors.primary,
                            unselectedItemColor: isDark
                                ? Colors.white.withValues(alpha: 0.78)
                                : AppColors.muted,
                            backgroundColor: bottomNavSurface,
                            elevation: 0,
                            onTap: changeTab,
                            items: [
                              BottomNavigationBarItem(
                                icon: const Icon(Icons.home_outlined),
                                activeIcon: const Icon(Icons.home),
                                label: context.tr('home'),
                              ),
                              BottomNavigationBarItem(
                                icon: tabIconWithBadge(
                                  icon: Icons.chat_bubble_outline,
                                  count: chatBadgeCount,
                                ),
                                activeIcon: tabIconWithBadge(
                                  icon: Icons.chat_bubble,
                                  count: chatBadgeCount,
                                ),
                                label: context.tr('chats'),
                              ),
                              BottomNavigationBarItem(
                                icon: tabIconWithBadge(
                                  icon: Icons.people_outline,
                                  count: friendBadgeCount,
                                ),
                                activeIcon: tabIconWithBadge(
                                  icon: Icons.people,
                                  count: friendBadgeCount,
                                ),
                                label: context.tr('friends'),
                              ),
                              BottomNavigationBarItem(
                                icon: const Icon(Icons.music_note_outlined),
                                activeIcon: const Icon(Icons.music_note),
                                label: context.tr('music'),
                              ),
                              BottomNavigationBarItem(
                                icon: profileTabIcon(active: false),
                                activeIcon: profileTabIcon(active: true),
                                label: context.tr('profile'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : null,
      ),
    );
  }
}
