import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../main.dart';
import '../localization/app_localizations.dart';
import '../services/auth_service.dart';
import '../services/push_service.dart';
import '../services/socket_service.dart';
import '../services/user_session_service.dart';
import 'privacy_policy_screen.dart';
import 'terms_of_use_screen.dart';

enum AuthMode { login, register, forgot, reset, googleRegister, googleLink }

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static const googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue:
        '819091584046-rcfr6utmaa06c2v4mltg7lbrlqsm744c.apps.googleusercontent.com',
  );

  final loginController = TextEditingController();
  final usernameController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();
  final resetTokenController = TextEditingController();

  final errors = <String, String>{};

  AuthMode mode = AuthMode.login;
  bool loading = false;
  bool showPassword = false;
  bool showConfirmPassword = false;
  String? authMessage;
  bool messageIsSuccess = false;
  bool acceptedTerms = false;
  bool confirmGoogleLink = false;
  String? googleIdToken;
  String? googleEmail;
  late final Future<void> googleInitialization;

  bool get isLogin => mode == AuthMode.login;
  bool get isRegister => mode == AuthMode.register;
  bool get isForgot => mode == AuthMode.forgot;
  bool get isReset => mode == AuthMode.reset;
  bool get isGoogleRegister => mode == AuthMode.googleRegister;
  bool get isGoogleLink => mode == AuthMode.googleLink;
  bool get canSubmit {
    if (loading) return false;
    if (!isLogin) return true;
    return loginController.text.trim().isNotEmpty &&
        passwordController.text.length >= 6;
  }

  final usernameRegex = RegExp(r'^[A-Za-z0-9]{3,15}$');
  final emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  @override
  void initState() {
    super.initState();
    googleInitialization = GoogleSignIn.instance.initialize(
      serverClientId: googleWebClientId,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      PushService.requestNotificationPermission();
    });
  }

  void setMessage(String message, {required bool success}) {
    setState(() {
      authMessage = message;
      messageIsSuccess = success;
    });
  }

  String localizeAuthError(Object error) {
    final raw = error.toString().replaceFirst('Exception: ', '');
    final lower = raw.toLowerCase();

    if (error is AuthApiException) {
      return switch (error.code) {
        'ACCOUNT_CONFLICT' => context.tr('google_username_taken'),
        'EMAIL_REGISTRATION_REQUIRED' => context.tr(
          'google_email_registration_required',
        ),
        _
            when lower.contains('current password') ||
                lower.contains('verification is invalid') =>
          context.tr('google_link_invalid_credentials'),
        _
            when lower.contains('does not match') ||
                lower.contains('already linked') =>
          context.tr('google_link_account_mismatch'),
        _ when error.statusCode == 429 => context.tr(
          'google_too_many_attempts',
        ),
        _ => context.tr('google_sign_in_failed'),
      };
    }
    if (error is GoogleSignInException) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        return context.tr('google_sign_in_cancelled');
      }
      return context.tr('google_sign_in_failed');
    }

    if (lower.contains('confirm') && lower.contains('email')) {
      return context.tr('error_confirm_email_before_login');
    }
    if (lower.contains('invalid') &&
        (lower.contains('credential') ||
            lower.contains('password') ||
            lower.contains('login'))) {
      return context.tr('error_invalid_login_credentials');
    }
    if (lower.contains('login error')) {
      return context.tr('error_login_failed');
    }
    return raw;
  }

  bool shouldShowResendVerification() {
    if (isGoogleRegister || isGoogleLink) return false;
    final message = authMessage?.toLowerCase() ?? '';
    return (isLogin && messageIsSuccess) ||
        message.contains('confirm') ||
        message.contains('email') ||
        message.contains('підтверд') ||
        message.contains('почт') ||
        message.contains('подтверд');
  }

  void switchMode(AuthMode nextMode) {
    setState(() {
      mode = nextMode;
      authMessage = null;
      messageIsSuccess = false;
      errors.clear();
      if (nextMode == AuthMode.login) {
        passwordController.clear();
        confirmPasswordController.clear();
        resetTokenController.clear();
        googleIdToken = null;
        googleEmail = null;
        acceptedTerms = false;
        confirmGoogleLink = false;
      }
    });
  }

  String? validateField(String name, String value) {
    if (name == 'username') {
      if (value.isEmpty) return null;
      if (!usernameRegex.hasMatch(value)) {
        return context.tr('error_username_rules');
      }
    }

    if (name == 'email') {
      if (value.contains(' ')) return context.tr('error_email_no_spaces');
      if (value.isNotEmpty && !emailRegex.hasMatch(value)) {
        return context.tr('error_invalid_email');
      }
    }

    if (name == 'password') {
      if (value.contains(' ')) return context.tr('error_password_no_spaces');
      if (value.isNotEmpty && value.length < 6) {
        return context.tr('error_min_6');
      }
    }

    if (name == 'confirmPassword' && value != passwordController.text) {
      return context.tr('error_passwords_not_match');
    }

    return null;
  }

  void onFieldChanged(String name, String value) {
    final error = validateField(name, value);

    setState(() {
      if (error == null || error.isEmpty) {
        errors.remove(name);
      } else {
        errors[name] = error;
      }
    });
  }

  bool validateRegisterForm() {
    final username = usernameController.text.trim();
    final email = emailController.text.trim();
    final password = passwordController.text;
    final confirmPassword = confirmPasswordController.text;

    if (!acceptedTerms) {
      setMessage(_legalCopy['acceptRequired']!, success: false);
      return false;
    }

    if (!usernameRegex.hasMatch(username)) {
      setMessage(context.tr('error_username_rules'), success: false);
      return false;
    }

    if (!emailRegex.hasMatch(email)) {
      setMessage(context.tr('error_invalid_email'), success: false);
      return false;
    }

    if (password.contains(' ') || password.length < 6) {
      setMessage(context.tr('error_password_min_6'), success: false);
      return false;
    }

    if (password != confirmPassword) {
      setMessage(context.tr('error_passwords_not_match'), success: false);
      return false;
    }

    return true;
  }

  String extractResetToken(String rawValue) {
    final value = rawValue.trim();
    if (value.isEmpty) return '';

    final uri = Uri.tryParse(value);
    final token = uri?.queryParameters['token'];
    if (token != null && token.isNotEmpty) return token;

    return value;
  }

  Future<void> login() async {
    setState(() {
      loading = true;
      authMessage = null;
      messageIsSuccess = false;
    });

    try {
      final result = await AuthService().login(
        login: loginController.text.trim(),
        password: passwordController.text,
      );
      await completeSession(result);
    } catch (e) {
      setMessage(localizeAuthError(e), success: false);
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> completeSession(AuthResult result) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', result.token);
    await UserSessionService.setAvatar(result.user.avatar ?? '');
    await prefs.setString('userId', result.user.id.toString());
    await prefs.setString('username', result.user.username);
    await AppLanguage.instance.set(
      result.user.language ?? AppLanguage.instance.code,
    );

    SocketService.instance.disconnect();
    await Future.delayed(const Duration(milliseconds: 200));
    SocketService.instance.setAppForeground(
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
    await SocketService.instance.connect();
    SocketService.instance.joinUser(result.user.id.toString());
    await PushService.sendTokenToServer();

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) =>
            const MainTabsScreen(requestFullScreenPermissionAfterLogin: true),
      ),
    );
  }

  Future<void> signInWithGoogle() async {
    final unavailableMessage = context.tr('google_sign_in_unavailable');
    final missingTokenMessage = context.tr('google_token_missing');
    String? selectedToken;
    String? selectedEmail;
    setState(() {
      loading = true;
      authMessage = null;
      messageIsSuccess = false;
    });
    try {
      await googleInitialization;
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw Exception(unavailableMessage);
      }
      await GoogleSignIn.instance.signOut();
      final account = await GoogleSignIn.instance.authenticate();
      final token = account.authentication.idToken;
      if (token == null || token.isEmpty) {
        throw Exception(missingTokenMessage);
      }
      selectedToken = token;
      selectedEmail = account.email;
      final result = await AuthService().googleLogin(idToken: token);
      if (result.session != null) {
        await completeSession(result.session!);
        return;
      }
      if (!mounted || !result.registrationRequired) return;
      setState(() {
        googleIdToken = token;
        googleEmail = result.email ?? account.email;
        usernameController.clear();
        acceptedTerms = false;
        mode = AuthMode.googleRegister;
      });
    } on AuthApiException catch (error) {
      if (!mounted) return;
      if (error.code == 'GOOGLE_LINK_REQUIRED') {
        if (selectedToken != null) {
          setState(() {
            googleIdToken = selectedToken;
            googleEmail = selectedEmail;
            loginController.clear();
            passwordController.clear();
            confirmGoogleLink = false;
            mode = AuthMode.googleLink;
          });
          return;
        }
      }
      setMessage(localizeAuthError(error), success: false);
    } catch (error) {
      if (mounted) setMessage(localizeAuthError(error), success: false);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> completeGoogleRegistration() async {
    final token = googleIdToken;
    final username = usernameController.text.trim();
    final failedMessage = context.tr('google_sign_in_failed');
    if (token == null) {
      setMessage(context.tr('google_session_expired'), success: false);
      return;
    }
    if (!usernameRegex.hasMatch(username)) {
      setMessage(context.tr('error_username_rules'), success: false);
      return;
    }
    if (!acceptedTerms) {
      setMessage(_legalCopy['acceptRequired']!, success: false);
      return;
    }
    setState(() => loading = true);
    try {
      final result = await AuthService().googleLogin(
        idToken: token,
        username: username,
        language: AppLanguage.instance.code,
        acceptTerms: true,
      );
      if (result.session == null) {
        throw Exception(failedMessage);
      }
      await completeSession(result.session!);
    } catch (error) {
      if (mounted) setMessage(localizeAuthError(error), success: false);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> linkGoogleAndLogin() async {
    final token = googleIdToken;
    if (token == null) {
      setMessage(context.tr('google_session_expired'), success: false);
      return;
    }
    if (loginController.text.trim().isEmpty ||
        passwordController.text.isEmpty ||
        !confirmGoogleLink) {
      setMessage(context.tr('google_link_fields_required'), success: false);
      return;
    }
    setState(() => loading = true);
    try {
      final service = AuthService();
      final session = await service.login(
        login: loginController.text.trim(),
        password: passwordController.text,
      );
      await service.linkGoogle(
        freedomToken: session.token,
        idToken: token,
        password: passwordController.text,
      );
      await completeSession(session);
    } catch (error) {
      if (mounted) setMessage(localizeAuthError(error), success: false);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> register() async {
    if (!validateRegisterForm()) return;

    setState(() {
      loading = true;
      authMessage = null;
      messageIsSuccess = false;
    });

    try {
      await AuthService().register(
        username: usernameController.text.trim(),
        email: emailController.text.trim(),
        password: passwordController.text,
        language: AppLanguage.instance.code,
      );
      if (!mounted) return;

      passwordController.clear();
      confirmPasswordController.clear();

      setState(() {
        mode = AuthMode.login;
      });
      setMessage(context.tr('register_success_confirm_email'), success: true);
    } catch (e) {
      setMessage(localizeAuthError(e), success: false);
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> sendResetLink() async {
    final email = emailController.text.trim();

    if (!emailRegex.hasMatch(email)) {
      setMessage(context.tr('error_invalid_email'), success: false);
      return;
    }

    setState(() {
      loading = true;
      authMessage = null;
      messageIsSuccess = false;
    });

    try {
      await AuthService().forgotPassword(email: email);
      if (!mounted) return;
      setMessage(context.tr('reset_link_sent'), success: true);
    } catch (e) {
      setMessage(localizeAuthError(e), success: false);
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> resetPassword() async {
    final token = extractResetToken(resetTokenController.text);
    final password = passwordController.text;
    final confirmPassword = confirmPasswordController.text;

    if (token.isEmpty) {
      setMessage(context.tr('error_paste_reset_link'), success: false);
      return;
    }

    if (password.isEmpty || confirmPassword.isEmpty) {
      setMessage(context.tr('error_fill_both_fields'), success: false);
      return;
    }

    if (password != confirmPassword) {
      setMessage(context.tr('error_passwords_not_match'), success: false);
      return;
    }

    if (password.contains(' ') || password.length < 6) {
      setMessage(context.tr('error_password_min_6'), success: false);
      return;
    }

    setState(() {
      loading = true;
      authMessage = null;
      messageIsSuccess = false;
    });

    try {
      await AuthService().resetPassword(token: token, password: password);
      if (!mounted) return;
      passwordController.clear();
      confirmPasswordController.clear();
      resetTokenController.clear();
      setMessage(context.tr('password_reset_success'), success: true);
      await Future.delayed(const Duration(milliseconds: 1200));
      if (mounted) switchMode(AuthMode.login);
    } catch (e) {
      setMessage(localizeAuthError(e), success: false);
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> resendVerification() async {
    final email = isLogin
        ? loginController.text.trim()
        : emailController.text.trim();

    if (!emailRegex.hasMatch(email)) {
      setMessage(context.tr('error_enter_email_to_resend'), success: false);
      return;
    }

    setState(() {
      loading = true;
    });

    try {
      await AuthService().resendVerificationEmail(email: email);
      if (!mounted) return;
      setMessage(context.tr('verification_email_sent'), success: true);
    } catch (e) {
      setMessage(localizeAuthError(e), success: false);
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  Future<void> submit() async {
    if (!canSubmit) return;

    if (isGoogleRegister) {
      await completeGoogleRegistration();
    } else if (isGoogleLink) {
      await linkGoogleAndLogin();
    } else if (isLogin) {
      await login();
    } else if (isRegister) {
      await register();
    } else if (isForgot) {
      await sendResetLink();
    } else {
      await resetPassword();
    }
  }

  @override
  void dispose() {
    loginController.dispose();
    usernameController.dispose();
    emailController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    resetTokenController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (mode) {
      AuthMode.login => context.tr('login_title'),
      AuthMode.register => context.tr('register_title'),
      AuthMode.forgot => context.tr('forgot_password'),
      AuthMode.reset => context.tr('reset_password'),
      AuthMode.googleRegister => context.tr('google_complete_registration'),
      AuthMode.googleLink => context.tr('google_link_title'),
    };

    return Theme(
      data: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff2563eb),
          brightness: Brightness.light,
        ),
      ),
      child: Scaffold(
        backgroundColor: const Color(0xfff3f4f6),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 390),
                padding: const EdgeInsets.fromLTRB(22, 30, 22, 30),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 55,
                      offset: const Offset(0, 20),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w700,
                        color: Color(0xff111827),
                      ),
                    ),
                    const SizedBox(height: 26),
                    if (authMessage != null) ...[
                      messageBox(authMessage!, success: messageIsSuccess),
                      if (shouldShowResendVerification()) ...[
                        TextButton(
                          onPressed: loading ? null : resendVerification,
                          child: Text(context.tr('resend_verification')),
                        ),
                      ],
                      const SizedBox(height: 14),
                    ],
                    ...formFields(),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 54,
                      child: ElevatedButton(
                        onPressed: canSubmit ? submit : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xff2563eb),
                          disabledBackgroundColor: const Color(0xffeef0f7),
                          foregroundColor: Colors.white,
                          disabledForegroundColor: const Color(0xff64748b),
                          elevation: canSubmit ? 3 : 0,
                          shadowColor: const Color(0x332563eb),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: loading
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                submitLabel,
                                style: const TextStyle(fontSize: 17),
                              ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    bottomActions(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get submitLabel {
    if (isGoogleRegister) return context.tr('google_complete_registration');
    if (isGoogleLink) return context.tr('google_link_and_login');
    if (isLogin) return context.tr('login');
    if (isRegister) return context.tr('create_account');
    if (isForgot) return context.tr('send_reset_link');
    return context.tr('reset_password');
  }

  List<Widget> formFields() {
    if (isGoogleRegister) {
      return [
        Text(
          context.tr('google_create_username'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16),
        ),
        if (googleEmail != null) ...[
          const SizedBox(height: 8),
          Text(
            googleEmail!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xff64748b)),
          ),
        ],
        const SizedBox(height: 16),
        authTextField(
          controller: usernameController,
          name: 'username',
          hintText: context.tr('username'),
          icon: Icons.person_outline,
        ),
        const SizedBox(height: 12),
        legalConsent(
          value: acceptedTerms,
          onChanged: (value) => setState(() => acceptedTerms = value),
        ),
      ];
    }

    if (isGoogleLink) {
      return [
        Text(
          context.tr('google_link_explanation'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 15),
        ),
        if (googleEmail != null) ...[
          const SizedBox(height: 8),
          Text(
            googleEmail!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xff64748b)),
          ),
        ],
        const SizedBox(height: 16),
        authTextField(
          controller: loginController,
          name: 'login',
          hintText: context.tr('email_or_username'),
          icon: Icons.person_outline,
        ),
        const SizedBox(height: 14),
        passwordField(
          controller: passwordController,
          hintText: context.tr('password'),
          show: showPassword,
          onToggle: () => setState(() => showPassword = !showPassword),
        ),
        const SizedBox(height: 12),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: confirmGoogleLink,
          onChanged: (value) =>
              setState(() => confirmGoogleLink = value == true),
          title: Text(context.tr('google_link_confirmation')),
        ),
      ];
    }

    if (isForgot) {
      return [
        authTextField(
          controller: emailController,
          name: 'email',
          hintText: context.tr('enter_your_email'),
          icon: Icons.email_outlined,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => switchMode(AuthMode.reset),
          child: Text(context.tr('have_reset_link')),
        ),
      ];
    }

    if (isReset) {
      return [
        TextField(
          controller: resetTokenController,
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.link),
            hintText: context.tr('paste_reset_link'),
            border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
          ),
        ),
        const SizedBox(height: 14),
        passwordField(
          controller: passwordController,
          hintText: context.tr('new_password'),
          show: showPassword,
          onToggle: () {
            setState(() {
              showPassword = !showPassword;
            });
          },
        ),
        const SizedBox(height: 14),
        passwordField(
          controller: confirmPasswordController,
          name: 'confirmPassword',
          hintText: context.tr('confirm_new_password'),
          show: showConfirmPassword,
          onToggle: () {
            setState(() {
              showConfirmPassword = !showConfirmPassword;
            });
          },
        ),
      ];
    }

    return [
      if (isRegister) ...[
        authTextField(
          controller: usernameController,
          name: 'username',
          hintText: context.tr('registration_username_hint'),
          icon: Icons.person_outline,
        ),
        const SizedBox(height: 14),
      ],
      authTextField(
        controller: isLogin ? loginController : emailController,
        name: isLogin ? 'login' : 'email',
        hintText: context.tr(isLogin ? 'email_or_username' : 'email'),
        icon: Icons.email_outlined,
        keyboardType: TextInputType.emailAddress,
      ),
      const SizedBox(height: 14),
      passwordField(
        controller: passwordController,
        hintText: context.tr('password'),
        show: showPassword,
        onToggle: () {
          setState(() {
            showPassword = !showPassword;
          });
        },
      ),
      if (isRegister) ...[
        const SizedBox(height: 14),
        passwordField(
          controller: confirmPasswordController,
          name: 'confirmPassword',
          hintText: context.tr('confirm_password'),
          show: showConfirmPassword,
          onToggle: () {
            setState(() {
              showConfirmPassword = !showConfirmPassword;
            });
          },
        ),
        const SizedBox(height: 12),
        legalConsent(
          value: acceptedTerms,
          onChanged: (value) => setState(() => acceptedTerms = value),
        ),
      ],
      if (isLogin) ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => switchMode(AuthMode.forgot),
            child: Text(context.tr('forgot_your_password')),
          ),
        ),
      ],
    ];
  }

  Widget legalConsent({
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Checkbox(value: value, onChanged: (next) => onChanged(next == true)),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  Text(_legalCopy['agree']!),
                  _legalLink(
                    _legalCopy['terms']!,
                    () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const TermsOfUseScreen(),
                      ),
                    ),
                  ),
                  Text(_legalCopy['and']!),
                ],
              ),
              _legalLink(
                _legalCopy['privacy']!,
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const PrivacyPolicyScreen(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Map<String, String> get _legalCopy {
    const values = {
      'en': {
        'agree': 'I agree to',
        'terms': 'Terms of Use',
        'and': 'and',
        'privacy': 'Privacy Policy',
        'acceptRequired': 'Accept the Terms of Use and Privacy Policy',
      },
      'uk': {
        'agree': 'Я погоджуюся з',
        'terms': 'Правилами користування',
        'and': 'та',
        'privacy': 'Політикою конфіденційності',
        'acceptRequired':
            'Прийміть Правила користування та Політику конфіденційності',
      },
      'ru': {
        'agree': 'Я соглашаюсь с',
        'terms': 'Правилами использования',
        'and': 'и',
        'privacy': 'Политикой конфиденциальности',
        'acceptRequired':
            'Примите Правила использования и Политику конфиденциальности',
      },
    };
    return values[AppLanguage.instance.code] ?? values['en']!;
  }

  Widget _legalLink(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text(
          label,
          style: TextStyle(color: Theme.of(context).colorScheme.primary),
        ),
      ),
    );
  }

  Widget authTextField({
    required TextEditingController controller,
    required String name,
    required String hintText,
    required IconData icon,
    TextInputType? keyboardType,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          keyboardType: keyboardType,
          onChanged: (value) => onFieldChanged(name, value),
          decoration: InputDecoration(
            prefixIcon: Icon(icon),
            hintText: hintText,
            border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
          ),
        ),
        if (errors[name] != null) ...[
          const SizedBox(height: 6),
          Text(
            errors[name]!,
            style: const TextStyle(color: Colors.red, fontSize: 12),
          ),
        ],
      ],
    );
  }

  Widget passwordField({
    required TextEditingController controller,
    required String hintText,
    required bool show,
    required VoidCallback onToggle,
    String name = 'password',
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          obscureText: !show,
          onChanged: (value) {
            onFieldChanged(name, value);
            if (name == 'password' &&
                confirmPasswordController.text.isNotEmpty) {
              onFieldChanged('confirmPassword', confirmPasswordController.text);
            }
          },
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.lock_outline),
            hintText: hintText,
            border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
            suffixIcon: IconButton(
              icon: Icon(
                show
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: onToggle,
            ),
          ),
        ),
        if (errors[name] != null) ...[
          const SizedBox(height: 6),
          Text(
            errors[name]!,
            style: const TextStyle(color: Colors.red, fontSize: 12),
          ),
        ],
      ],
    );
  }

  Widget messageBox(String message, {required bool success}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: success ? const Color(0xffecfdf5) : const Color(0xffffeeee),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: TextStyle(color: success ? const Color(0xff047857) : Colors.red),
      ),
    );
  }

  Widget googleAuthButton() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton.icon(
        onPressed: loading ? null : signInWithGoogle,
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? const Color(0xfff1f3f4)
                : Colors.white,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? const Color(0xff9aa0a6)
                : const Color(0xff1f1f1f),
          ),
          side: WidgetStateProperty.resolveWith(
            (states) => BorderSide(
              color: states.contains(WidgetState.disabled)
                  ? const Color(0xffdadce0)
                  : const Color(0xff747775),
            ),
          ),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
          ),
          overlayColor: WidgetStateProperty.all(const Color(0x142F6FED)),
          textStyle: WidgetStateProperty.all(
            const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.1,
            ),
          ),
        ),
        icon: const _GoogleGLogo(size: 20),
        label: Text(context.tr('continue_with_google')),
      ),
    );
  }

  Widget bottomActions() {
    if (isGoogleRegister || isGoogleLink) {
      return OutlinedButton(
        onPressed: loading
            ? null
            : () async {
                await GoogleSignIn.instance.signOut();
                if (mounted) switchMode(AuthMode.login);
              },
        child: Text(context.tr('cancel')),
      );
    }

    if (isForgot || isReset) {
      return OutlinedButton(
        onPressed: loading ? null : () => switchMode(AuthMode.login),
        child: Text(context.tr('back_to_login')),
      );
    }

    if (isLogin) {
      return Column(
        children: [
          googleAuthButton(),
          const SizedBox(height: 20),
          Text(
            '${context.tr('dont_have_account').split('? ').first}?',
            style: const TextStyle(color: Color(0xff64748b)),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: OutlinedButton(
              onPressed: loading ? null : () => switchMode(AuthMode.register),
              child: Text(context.tr('create_account')),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        googleAuthButton(),
        const SizedBox(height: 20),
        Text(
          '${context.tr('already_have_account').split('? ').first}?',
          style: const TextStyle(color: Color(0xff64748b)),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: OutlinedButton(
            onPressed: loading ? null : () => switchMode(AuthMode.login),
            child: Text(context.tr('login')),
          ),
        ),
      ],
    );
  }
}

class _GoogleGLogo extends StatelessWidget {
  final double size;

  const _GoogleGLogo({this.size = 20});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: const _GoogleGLogoPainter(),
    );
  }
}

class _GoogleGLogoPainter extends CustomPainter {
  const _GoogleGLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 48;
    canvas.save();
    canvas.translate(
      (size.width - 48 * scale) / 2,
      (size.height - 48 * scale) / 2,
    );
    canvas.scale(scale);

    final yellow = Path()
      ..moveTo(43.611, 20)
      ..lineTo(24, 20)
      ..lineTo(24, 28)
      ..lineTo(35.303, 28)
      ..cubicTo(33.654, 32.657, 29.223, 36, 24, 36)
      ..cubicTo(17.373, 36, 12, 30.627, 12, 24)
      ..cubicTo(12, 17.373, 17.373, 12, 24, 12)
      ..cubicTo(27.059, 12, 29.842, 13.154, 31.961, 15.039)
      ..lineTo(37.618, 9.382)
      ..cubicTo(34.046, 6.053, 29.268, 4, 24, 4)
      ..cubicTo(12.955, 4, 4, 12.955, 4, 24)
      ..cubicTo(4, 35.045, 12.955, 44, 24, 44)
      ..cubicTo(35.045, 44, 44, 35.045, 44, 24)
      ..cubicTo(44, 22.659, 43.862, 21.35, 43.611, 20)
      ..close();
    canvas.drawPath(yellow, Paint()..color = const Color(0xffffc107));

    final red = Path()
      ..moveTo(6.306, 14.691)
      ..lineTo(12.877, 19.51)
      ..cubicTo(14.655, 15.108, 18.961, 12, 24, 12)
      ..cubicTo(27.059, 12, 29.842, 13.154, 31.961, 15.039)
      ..lineTo(37.618, 9.382)
      ..cubicTo(34.046, 6.053, 29.268, 4, 24, 4)
      ..cubicTo(16.318, 4, 9.656, 8.337, 6.306, 14.691)
      ..close();
    canvas.drawPath(red, Paint()..color = const Color(0xffff3d00));

    final green = Path()
      ..moveTo(24, 44)
      ..cubicTo(29.166, 44, 33.86, 42.023, 37.409, 38.808)
      ..lineTo(31.219, 33.57)
      ..cubicTo(29.211, 35.091, 26.715, 36, 24, 36)
      ..cubicTo(18.798, 36, 14.381, 32.683, 12.717, 28.054)
      ..lineTo(6.195, 33.079)
      ..cubicTo(9.505, 39.556, 16.227, 44, 24, 44)
      ..close();
    canvas.drawPath(green, Paint()..color = const Color(0xff4caf50));

    final blue = Path()
      ..moveTo(43.611, 20)
      ..lineTo(24, 20)
      ..lineTo(24, 28)
      ..lineTo(35.303, 28)
      ..cubicTo(34.511, 30.237, 33.072, 32.166, 31.216, 33.571)
      ..lineTo(37.406, 38.809)
      ..cubicTo(36.971, 39.205, 44, 34, 44, 24)
      ..cubicTo(44, 22.659, 43.862, 21.35, 43.611, 20)
      ..close();
    canvas.drawPath(blue, Paint()..color = const Color(0xff1976d2));

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GoogleGLogoPainter oldDelegate) => false;
}
