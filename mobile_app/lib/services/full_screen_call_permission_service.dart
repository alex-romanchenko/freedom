import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../localization/app_localizations.dart';

class FullScreenCallPermissionService {
  static const _suppressPromptKey =
      'suppress_full_screen_call_permission_prompt';

  static Future<bool> isAllowed() async {
    if (!Platform.isAndroid) return true;

    try {
      return await FlutterCallkitIncoming.canUseFullScreenIntent() == true;
    } catch (error) {
      debugPrint('FULL SCREEN CALL PERMISSION CHECK ERROR: $error');
      return false;
    }
  }

  static Future<bool> requestAccess() async {
    if (!Platform.isAndroid) return true;
    if (await isAllowed()) return true;

    final resumeObserver = _SettingsResumeObserver();
    WidgetsBinding.instance.addObserver(resumeObserver);
    try {
      await FlutterCallkitIncoming.requestFullIntentPermission();
      await resumeObserver.waitForReturn().timeout(
        const Duration(minutes: 2),
        onTimeout: () => false,
      );
      return isAllowed();
    } catch (error) {
      debugPrint('FULL SCREEN CALL PERMISSION REQUEST ERROR: $error');
      return false;
    } finally {
      WidgetsBinding.instance.removeObserver(resumeObserver);
    }
  }

  static Future<bool> prepareOutgoingCall(BuildContext context) async {
    if (!Platform.isAndroid) return true;

    try {
      final allowed = await isAllowed();
      if (allowed || !context.mounted) return true;

      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_suppressPromptKey) == true) return true;
      if (!context.mounted) return true;

      await _showPermissionPrompt(context);
      return true;
    } catch (error) {
      debugPrint('FULL SCREEN CALL PERMISSION ERROR: $error');
      return true;
    }
  }

  static Future<void> promptAfterLogin(BuildContext context) async {
    if (!Platform.isAndroid || !context.mounted) return;
    if (await isAllowed() || !context.mounted) return;

    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_suppressPromptKey) == true || !context.mounted) return;

    await _showPermissionPrompt(context);
  }

  static Future<void> _showPermissionPrompt(BuildContext context) async {
    var dontAskAgain = false;
    final enable =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              icon: const Icon(
                Icons.phone_in_talk_rounded,
                color: Color(0xFF2F80ED),
                size: 34,
              ),
              title: Text(
                dialogContext.tr('full_screen_permission_title'),
                textAlign: TextAlign.center,
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    dialogContext.tr('full_screen_permission_body'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    value: dontAskAgain,
                    onChanged: (value) {
                      setDialogState(() => dontAskAgain = value ?? false);
                    },
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      dialogContext.tr('full_screen_permission_dont_ask_again'),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(dialogContext.tr('full_screen_permission_later')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(
                    dialogContext.tr('full_screen_permission_enable'),
                  ),
                ),
              ],
            ),
          ),
        ) ??
        false;

    final prefs = await SharedPreferences.getInstance();
    if (!enable) {
      if (dontAskAgain) {
        await prefs.setBool(_suppressPromptKey, true);
      }
      return;
    }

    await prefs.remove(_suppressPromptKey);
    await requestAccess();
  }
}

class _SettingsResumeObserver with WidgetsBindingObserver {
  final Completer<bool> _returned = Completer<bool>();
  bool _leftApp = false;

  Future<bool> waitForReturn() => _returned.future;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _leftApp = true;
      return;
    }

    if (state == AppLifecycleState.resumed &&
        _leftApp &&
        !_returned.isCompleted) {
      _returned.complete(true);
    }
  }
}
