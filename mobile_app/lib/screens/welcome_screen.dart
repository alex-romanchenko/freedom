import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../localization/app_localizations.dart';
import '../widgets/language_selector.dart';
import 'auth_screen.dart';
import 'privacy_policy_screen.dart';
import 'terms_of_use_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  static const _copy = {
    'en': {
      'tagline': 'Your world of free communication',
      'start': 'Start',
      'privacy': 'Privacy Policy',
      'terms': 'Terms of Use',
    },
    'uk': {
      'tagline': 'Твій світ вільного спілкування',
      'start': 'Почати',
      'privacy': 'Політика конфіденційності',
      'terms': 'Правила користування',
    },
    'ru': {
      'tagline': 'Твой мир свободного общения',
      'start': 'Начать',
      'privacy': 'Политика конфиденциальности',
      'terms': 'Правила использования',
    },
  };

  String _text(String language, String key) {
    return _copy[language]?[key] ?? _copy['en']![key]!;
  }

  Future<void> _start(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('welcomeCompleted', true);
    if (!context.mounted) return;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const AuthScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final language = AppLanguageScope.of(context);

    return Theme(
      data: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff2fa8ef),
          brightness: Brightness.light,
        ),
      ),
      child: Scaffold(
        backgroundColor: const Color(0xfff7f9fc),
        body: SafeArea(
          child: ListenableBuilder(
            listenable: language,
            builder: (context, _) {
              final code = language.code;
              return Padding(
                padding: const EdgeInsets.fromLTRB(24, 30, 24, 20),
                child: Column(
                  children: [
                    const Spacer(flex: 2),
                    Container(
                      width: 132,
                      height: 132,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(42),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x332fa8ef),
                            blurRadius: 30,
                            offset: Offset(0, 14),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(42),
                        child: Image.asset(
                          'assets/app_icon_concepts/freedom_play_store_512.png',
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(height: 30),
                    const Text(
                      'Freedom',
                      style: TextStyle(
                        color: Color(0xff101828),
                        fontSize: 42,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _text(code, 'tagline'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xff667085),
                        fontSize: 18,
                        height: 1.35,
                      ),
                    ),
                    const Spacer(flex: 3),
                    SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: FilledButton(
                        onPressed: () => _start(context),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xff2f80ed),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: Text(
                          _text(code, 'start'),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const LanguageSelector(),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const PrivacyPolicyScreen(),
                          ),
                        );
                      },
                      child: Text(_text(code, 'privacy')),
                    ),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const TermsOfUseScreen(),
                        ),
                      ),
                      child: Text(_text(code, 'terms')),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
