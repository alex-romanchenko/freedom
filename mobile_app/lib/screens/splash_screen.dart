import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_screen.dart';
import 'welcome_screen.dart';
import '../main.dart';
import '../services/socket_service.dart';
import '../services/push_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    checkAuth();
  }

  Future<void> checkAuth() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');

    if (!mounted) return;

    if (token != null && token.isNotEmpty) {
      final protectInitialCallHandoff =
          prefs.getString('pendingAcceptedCall') != null ||
          prefs.getString('lastIncomingCallExtra') != null;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => MainTabsScreen(
            protectInitialCallHandoff: protectInitialCallHandoff,
          ),
        ),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_initializeAuthenticatedServices());
      });
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => prefs.getBool('welcomeCompleted') == true
              ? const AuthScreen()
              : const WelcomeScreen(),
        ),
      );
    }
  }

  Future<void> _initializeAuthenticatedServices() async {
    final socket = SocketService.instance;
    socket.setAppForeground(
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
    await socket.connect();
    await PushService.sendTokenToServer();
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
