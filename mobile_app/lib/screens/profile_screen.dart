import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/friend_model.dart';
import '../models/photo_model.dart';
import '../models/post_model.dart';
import '../models/profile_model.dart';
import '../services/friend_service.dart';
import '../services/full_screen_call_permission_service.dart';
import '../services/photo_service.dart';
import '../services/profile_service.dart';
import '../services/socket_service.dart';
import '../services/main_tab_navigation_service.dart';
import '../services/push_service.dart';
import '../services/user_session_service.dart';
import '../theme/app_theme_controller.dart';
import '../utils/identity_colors.dart';
import '../widgets/post_card.dart';
import '../widgets/profile_surface_style.dart';
import '../widgets/language_selector.dart';
import '../widgets/cached_media.dart';
import '../widgets/global_audio_mini_player.dart';
import 'auth_screen.dart';
import 'avatar_crop_screen.dart';
import 'image_view_screen.dart';
import 'photo_details_screen.dart';
import 'photos_screen.dart';
import 'notifications_screen.dart';
import 'user_friends_screen.dart';
import 'blocked_users_screen.dart';
import 'user_profile_screen.dart';

class ProfileScreen extends StatefulWidget {
  final VoidCallback? onLoggedOut;
  final int notificationCount;
  final ValueListenable<int>? notificationCountListenable;
  final VoidCallback? onNotificationsRead;
  final VoidCallback? onUnreadChanged;

  const ProfileScreen({
    super.key,
    this.onLoggedOut,
    this.notificationCount = 0,
    this.notificationCountListenable,
    this.onNotificationsRead,
    this.onUnreadChanged,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with WidgetsBindingObserver {
  final ProfileService _profileService = ProfileService();
  final FriendService _friendService = FriendService();
  final PhotoService _photoService = PhotoService();
  final ImagePicker _picker = ImagePicker();

  ProfileModel? profile;

  List<PostModel> posts = [];
  List<FriendModel> friends = [];
  List<PhotoModel> photos = [];
  PhotoModel? avatarPhoto;

  bool isLoading = true;
  bool isSaving = false;
  bool? fullScreenCallsAllowed;
  String? error;

  final usernameController = TextEditingController();
  final displayNameController = TextEditingController();
  final firstNameController = TextEditingController();
  final lastNameController = TextEditingController();
  final birthDateController = TextEditingController();
  final cityController = TextEditingController();
  final countryController = TextEditingController();

  String gender = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    loadProfile();
    loadFullScreenCallPermission();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      loadFullScreenCallPermission();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    usernameController.dispose();
    displayNameController.dispose();
    firstNameController.dispose();
    lastNameController.dispose();
    birthDateController.dispose();
    cityController.dispose();
    countryController.dispose();
    super.dispose();
  }

  String formatDate(String? value) {
    if (value == null || value.isEmpty) return '';
    if (value.length >= 10) return value.substring(0, 10);
    return value;
  }

  Future<void> loadProfile() async {
    setState(() {
      isLoading = true;
      error = null;
    });

    try {
      final data = await _profileService.getMyProfile();

      if (!mounted) return;

      setState(() {
        profile = data;

        usernameController.text = data.username;
        displayNameController.text = data.displayName ?? '';
        firstNameController.text = data.firstName ?? '';
        lastNameController.text = data.lastName ?? '';
        birthDateController.text = formatDate(data.birthDate);
        cityController.text = data.city ?? '';
        countryController.text = data.country ?? '';
        gender = data.gender ?? '';
      });

      await loadProfileExtra();

      if (!mounted) return;

      setState(() {
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = e.toString();
        isLoading = false;
      });
    }
  }

  Future<void> loadProfileExtra() async {
    final user = profile;
    if (user == null) return;

    try {
      final friendsFuture = _friendService.getFriends();
      final photosFuture = _photoService.getUserPhotos(user.id);
      final avatarFuture = _photoService.getAvatarPhoto(user.id);

      final loadedFriends = await friendsFuture;
      final loadedPhotos = await photosFuture;
      final loadedAvatar = await avatarFuture;

      final prefs = await SharedPreferences.getInstance();
      final username = prefs.getString('username');

      List<PostModel> loadedPosts = [];

      if (username != null && username.isNotEmpty) {
        final full = await _profileService.getFullUserProfile(username);
        loadedPosts = full.posts;
      }

      if (!mounted) return;

      setState(() {
        friends = loadedFriends.take(4).toList();
        photos = loadedPhotos.take(3).toList();
        avatarPhoto = loadedAvatar;
        posts = loadedPosts;
      });
    } catch (e) {
      showError(e.toString());
    }
  }

  Future<void> pickAvatar() async {
    final oldAvatarUrl = ApiConfig.fileUrl(profile?.avatar);
    final image = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 95,
    );

    if (image == null) return;

    if (!mounted) return;
    final croppedPath = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => AvatarCropScreen(imagePath: image.path),
      ),
    );

    if (croppedPath == null) return;

    try {
      await _profileService.updateAvatar(croppedPath);

      final prefs = await SharedPreferences.getInstance();
      final updated = await _profileService.getMyProfile();
      final newAvatar = updated.avatar ?? '';
      await prefs.setString('avatar', newAvatar);
      await UserSessionService.setAvatar(newAvatar);
      await evictCachedImage(oldAvatarUrl);
      await evictCachedImage(ApiConfig.fileUrl(newAvatar));

      await loadProfile();
    } catch (e) {
      showError(e.toString());
    }
  }

  Future<void> openAvatar(ProfileModel user) async {
    if ((user.avatar ?? '').isEmpty) return;

    final details = avatarPhoto;
    final Route<void> route;
    if (details != null) {
      route = MaterialPageRoute(
        builder: (_) => PhotoDetailsScreen(
          photo: details,
          canManage: false,
          onChanged: loadProfileExtra,
        ),
      );
    } else {
      route = ImageViewScreen.route(
        ImageViewScreen(imageUrl: ApiConfig.fileUrl(user.avatar)),
      );
    }
    await Navigator.push(context, route);
  }

  Future<void> pickHeader() async {
    final image = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1800,
      maxHeight: 900,
      imageQuality: 82,
    );

    if (image == null) return;

    try {
      await _profileService.updateHeader(image.path);
      await loadProfile();
    } catch (e) {
      showError(e.toString());
    }
  }

  Future<void> loadFullScreenCallPermission() async {
    final allowed = await FullScreenCallPermissionService.isAllowed();
    if (!mounted) return;
    setState(() => fullScreenCallsAllowed = allowed);
  }

  Future<void> requestFullScreenCallPermission() async {
    await FullScreenCallPermissionService.requestAccess();
    await loadFullScreenCallPermission();
  }

  Future<void> saveProfile() async {
    setState(() {
      isSaving = true;
    });

    try {
      await _profileService.updateProfile(
        username: usernameController.text.trim(),
        displayName: displayNameController.text.trim(),
        firstName: firstNameController.text.trim(),
        lastName: lastNameController.text.trim(),
        birthDate: birthDateController.text.trim(),
        city: cityController.text.trim(),
        country: countryController.text.trim(),
        gender: gender,
      );

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('username', usernameController.text.trim());

      if (!mounted) return;

      Navigator.pop(context);
      await loadProfile();
    } catch (e) {
      showError(e.toString());
    } finally {
      if (mounted) {
        setState(() {
          isSaving = false;
        });
      }
    }
  }

  Future<void> confirmLogout() async {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xff171717) : Colors.white,
          surfaceTintColor: isDark ? const Color(0xff171717) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Text(
            context.tr('logout_question'),
            style: TextStyle(
              color: colors.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurface.withValues(alpha: 0.68),
              ),
              child: Text(context.tr('cancel')),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark
                    ? const Color(0xff2a1719)
                    : const Color(0xfffff1f2),
                foregroundColor: const Color(0xffdc2626),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              child: Text(context.tr('logout')),
            ),
          ],
        );
      },
    );

    if (result != true) return;

    final prefs = await SharedPreferences.getInstance();
    final userId = prefs.getString('userId');
    if (userId != null && userId.isNotEmpty) {
      SocketService.instance.emit('logoutUser', userId);
    }

    await PushService.deleteTokenFromServer();
    await PushService.deleteLocalToken();
    await _profileService.logout();
    SocketService.instance.disconnect();

    if (!mounted) return;

    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AuthScreen()),
      (_) => false,
    );
  }

  Future<void> openGooglePlayForUpdate() async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(
          'https://play.google.com/store/apps/details?id=org.myfreedomchat.freedom',
        ),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('update_check_failed'))),
      );
    }
  }

  Future<void> confirmDeleteAccount() async {
    final passwordController = TextEditingController();
    var deleting = false;
    var obscurePassword = true;
    String? dialogError;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> deleteAccount() async {
              final password = passwordController.text;
              if (password.isEmpty || deleting) return;

              setDialogState(() {
                deleting = true;
                dialogError = null;
              });

              try {
                final prefs = await SharedPreferences.getInstance();
                final userId = prefs.getString('userId');

                await _profileService.deleteAccount(password);
                if (userId != null && userId.isNotEmpty) {
                  SocketService.instance.emit('logoutUser', userId);
                }
                await PushService.deleteLocalToken();
                SocketService.instance.disconnect();

                if (!mounted || !dialogContext.mounted) return;
                Navigator.of(dialogContext).pop();
                Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const AuthScreen()),
                  (_) => false,
                );
              } catch (error) {
                final raw = error.toString().toLowerCase();
                setDialogState(() {
                  deleting = false;
                  dialogError = raw.contains('invalid password')
                      ? context.tr('delete_account_invalid_password')
                      : context.tr('delete_account_failed');
                });
              }
            }

            return AlertDialog(
              backgroundColor: isDark ? const Color(0xff171717) : Colors.white,
              surfaceTintColor: isDark ? const Color(0xff171717) : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              title: Text(
                context.tr('delete_account_title'),
                style: TextStyle(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('delete_account_warning'),
                    style: TextStyle(
                      color: colors.onSurface.withValues(alpha: 0.72),
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: passwordController,
                    obscureText: obscurePassword,
                    enabled: !deleting,
                    autofocus: true,
                    onSubmitted: (_) => deleteAccount(),
                    decoration: InputDecoration(
                      labelText: context.tr('delete_account_password'),
                      errorText: dialogError,
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        onPressed: () {
                          setDialogState(() {
                            obscurePassword = !obscurePassword;
                          });
                        },
                        icon: Icon(
                          obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: deleting
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: Text(context.tr('cancel')),
                ),
                ElevatedButton.icon(
                  onPressed: deleting ? null : deleteAccount,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark
                        ? const Color(0xff421f24)
                        : const Color(0xffffe4e6),
                    foregroundColor: const Color(0xffdc2626),
                    elevation: 0,
                  ),
                  icon: deleting
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_outline),
                  label: Text(context.tr('delete_account_confirm')),
                ),
              ],
            );
          },
        );
      },
    );

    // The dialog route may still rebuild its TextField during the dismissal
    // animation. Delaying disposal prevents a controller with dependents from
    // being disposed when the user cancels the dialog.
    Future<void>.delayed(
      const Duration(milliseconds: 350),
      passwordController.dispose,
    );
  }

  void openEditProfile() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final bottomInset = MediaQuery.of(context).viewInsets.bottom;
            final screenHeight = MediaQuery.sizeOf(context).height;

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(bottom: bottomInset),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: screenHeight * 0.86),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 42,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 18),
                              decoration: BoxDecoration(
                                color: Theme.of(
                                  context,
                                ).colorScheme.outlineVariant,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                          Text(
                            context.tr('edit_profile'),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 16),
                          input(
                            displayNameController,
                            context.tr('display_name'),
                          ),
                          input(usernameController, context.tr('username')),
                          input(firstNameController, context.tr('first_name')),
                          input(lastNameController, context.tr('last_name')),
                          input(birthDateController, context.tr('birth_date')),
                          input(cityController, context.tr('city')),
                          input(countryController, context.tr('country')),
                          DropdownButtonFormField<String>(
                            value: gender.isEmpty ? null : gender,
                            decoration: InputDecoration(
                              labelText: context.tr('gender'),
                              border: const OutlineInputBorder(),
                            ),
                            items: [
                              DropdownMenuItem(
                                value: 'female',
                                child: Text(context.tr('female')),
                              ),
                              DropdownMenuItem(
                                value: 'male',
                                child: Text(context.tr('male')),
                              ),
                              DropdownMenuItem(
                                value: 'other',
                                child: Text(context.tr('other')),
                              ),
                            ],
                            onChanged: (value) {
                              setModalState(() {
                                gender = value ?? '';
                              });
                            },
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: Text(context.tr('cancel')),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: ElevatedButton(
                                  onPressed: isSaving ? null : saveProfile,
                                  child: isSaving
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Text(context.tr('save')),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget input(TextEditingController controller, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  void showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void changeLanguage(String code) {
    _profileService.updateLanguage(code).catchError((_) {
      showError('Cannot update language');
    });
  }

  Widget languageBlock() {
    final theme = AppThemeScope.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ProfileSectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LanguageSelector(onChanged: changeLanguage),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: theme.toggle,
                icon: Icon(
                  theme.darkMode
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                  size: 18,
                ),
                label: Text(
                  context.tr(theme.darkMode ? 'day_mode' : 'night_mode'),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: isDark
                      ? const Color(0xff2a2a2a)
                      : const Color(0xffe5e7eb),
                  foregroundColor: isDark
                      ? const Color(0xfff3f4f6)
                      : const Color(0xff374151),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget fullScreenCallPermissionBlock() {
    if (fullScreenCallsAllowed != false) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12, bottom: 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xff242424) : const Color(0xfff3f4f6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.phone_in_talk_outlined, color: colors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              context.tr('full_screen_calls_disabled'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: requestFullScreenCallPermission,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              visualDensity: VisualDensity.compact,
            ),
            child: Text(context.tr('full_screen_permission_enable')),
          ),
        ],
      ),
    );
  }

  Widget buildCover(ProfileModel user) {
    final headerUrl = ApiConfig.fileUrl(user.headerImage);

    return Stack(
      children: [
        Container(
          height: 220,
          width: double.infinity,
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xff121212)
              : const Color(0xff0f172a),
          child: headerUrl.isNotEmpty
              ? CachedAppImage(
                  imageUrl: headerUrl,
                  fit: BoxFit.cover,
                  memCacheWidth: 1080,
                )
              : const Center(
                  child: Text(
                    'Freedom',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 42,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: ElevatedButton.icon(
            onPressed: pickHeader,
            icon: const Icon(Icons.photo_camera),
            label: Text(context.tr('cover')),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.black87,
              foregroundColor: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget buildAvatar(ProfileModel user) {
    final avatarUrl = ApiConfig.fileUrl(user.avatar);
    final identityKey = user.username;

    return SizedBox(
      width: 132,
      height: 132,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: avatarUrl.isEmpty ? null : () => openAvatar(user),
              child: SizedBox.square(
                dimension: 124,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircleAvatar(
                      radius: 62,
                      backgroundColor: IdentityColors.avatarBackground(
                        identityKey,
                      ),
                      backgroundImage: cachedImageProvider(
                        avatarUrl,
                        cacheSize: 384,
                      ),
                      child: avatarUrl.isEmpty
                          ? Text(
                              (user.displayName ?? user.username)
                                  .substring(0, 1)
                                  .toUpperCase(),
                              style: const TextStyle(
                                color: IdentityColors.avatarForeground,
                                fontSize: 42,
                                fontWeight: FontWeight.bold,
                              ),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 4,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: pickAvatar,
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: Colors.black87,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.add, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget detail(String label, String? value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            TextSpan(
              text: value == null || value.isEmpty
                  ? context.tr('not_specified')
                  : value,
            ),
          ],
        ),
      ),
    );
  }

  Widget friendsBlock() {
    return ProfileSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('friends'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: () {
                  final user = profile;
                  if (user == null) return;

                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => UserFriendsScreen(
                        username: user.username,
                        isMyProfile: true,
                      ),
                    ),
                  );
                },
                child: Text(context.tr('show_all')),
              ),
            ],
          ),

          const SizedBox(height: 12),

          if (friends.isEmpty)
            Text(context.tr('no_friends'))
          else
            SizedBox(
              height: 96,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: friends.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, index) {
                  final friend = friends[index];
                  final avatarUrl = ApiConfig.fileUrl(friend.avatar);
                  final identityKey =
                      friend.username ?? friend.displayName ?? '?';

                  return GestureDetector(
                    onTap: () {
                      if (friend.username == null || friend.username!.isEmpty) {
                        return;
                      }

                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              UserProfileScreen(username: friend.username!),
                        ),
                      );
                    },
                    child: SizedBox(
                      width: 76,
                      child: Column(
                        children: [
                          CircleAvatar(
                            radius: 30,
                            backgroundColor: IdentityColors.avatarBackground(
                              identityKey,
                            ),
                            foregroundColor: IdentityColors.avatarForeground,
                            backgroundImage: cachedImageProvider(avatarUrl),
                            child: avatarUrl.isEmpty
                                ? Text(
                                    (friend.displayName ??
                                            friend.username ??
                                            '?')[0]
                                        .toUpperCase(),
                                    style: const TextStyle(
                                      color: IdentityColors.avatarForeground,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            friend.displayName ?? friend.username ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget photosBlock() {
    return ProfileSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('photos'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final user = profile;
                  if (user == null) return;

                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          PhotosScreen(userId: user.id, canManage: true),
                    ),
                  );
                  if (mounted) await loadProfileExtra();
                },
                child: Text(context.tr('show_all')),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (photos.isEmpty)
            Text(context.tr('no_photos'))
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: photos.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
              itemBuilder: (_, index) {
                final photo = photos[index];

                return GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PhotoDetailsScreen(
                          photo: photo,
                          canManage: true,
                          onChanged: loadProfileExtra,
                        ),
                      ),
                    );
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: CachedAppImage(
                      imageUrl: ApiConfig.fileUrl(photo.image),
                      fit: BoxFit.cover,
                      memCacheWidth: 360,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget postsHeader() {
    return ProfileSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr('posts'),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          if (posts.isEmpty) ...[
            const SizedBox(height: 12),
            Text(context.tr('no_posts')),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = profile;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) MainTabNavigationService.openHome();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: MainTabNavigationService.openHome,
          ),
          title: Text(
            context.tr('profile'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          centerTitle: true,
          backgroundColor: Theme.of(context).colorScheme.surface,
          actions: [
            IconButton(
              tooltip: context.tr('notifications'),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => NotificationsScreen(
                      active: true,
                      returnWithNavigator: true,
                      onNotificationsRead: widget.onNotificationsRead,
                      onUnreadChanged: widget.onUnreadChanged,
                    ),
                  ),
                );
              },
              icon: widget.notificationCountListenable == null
                  ? Badge(
                      isLabelVisible: widget.notificationCount > 0,
                      label: Text(
                        widget.notificationCount > 99
                            ? '99+'
                            : '${widget.notificationCount}',
                      ),
                      child: const Icon(Icons.notifications_outlined),
                    )
                  : ValueListenableBuilder<int>(
                      valueListenable: widget.notificationCountListenable!,
                      builder: (context, count, _) => Badge(
                        isLabelVisible: count > 0,
                        label: Text(count > 99 ? '99+' : '$count'),
                        child: const Icon(Icons.notifications_outlined),
                      ),
                    ),
            ),
            PopupMenuButton<String>(
              tooltip: context.tr('account_options'),
              icon: const Icon(Icons.more_vert),
              color: isDark ? const Color(0xff1c1c1c) : Colors.white,
              surfaceTintColor: isDark ? const Color(0xff1c1c1c) : Colors.white,
              elevation: 8,
              onSelected: (value) async {
                if (value == 'logout') {
                  await confirmLogout();
                } else if (value == 'blocked') {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const BlockedUsersScreen(),
                    ),
                  );
                } else if (value == 'update') {
                  await openGooglePlayForUpdate();
                } else if (value == 'delete') {
                  await confirmDeleteAccount();
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'logout',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.logout),
                    title: Text(context.tr('logout')),
                  ),
                ),
                PopupMenuItem(
                  value: 'blocked',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.block_outlined),
                    title: Text(context.tr('blocked_users')),
                  ),
                ),
                PopupMenuItem(
                  value: 'update',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.system_update_alt),
                    title: Text(context.tr('check_for_updates')),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.delete_outline,
                      color: Color(0xffdc2626),
                    ),
                    title: Text(
                      context.tr('delete_account'),
                      style: const TextStyle(color: Color(0xffdc2626)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            const GlobalAudioMiniPlayer(),
            Expanded(
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : error != null
                  ? Center(child: Text(error!))
                  : user == null
                  ? Center(child: Text(context.tr('no_profile')))
                  : RefreshIndicator(
                      onRefresh: loadProfile,
                      child: ListView(
                        children: [
                          buildCover(user),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Transform.translate(
                                  offset: const Offset(0, -55),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      buildAvatar(user),
                                      const Spacer(),
                                      Container(
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          boxShadow: profileActionShadows(
                                            context,
                                          ),
                                        ),
                                        child: OutlinedButton(
                                          onPressed: openEditProfile,
                                          style: OutlinedButton.styleFrom(
                                            backgroundColor:
                                                profileActionBackground(
                                                  context,
                                                ),
                                            foregroundColor:
                                                profileActionForeground(
                                                  context,
                                                ),
                                            side: BorderSide.none,
                                          ),
                                          child: Text(context.tr('edit')),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Transform.translate(
                                  offset: const Offset(0, -38),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      ProfileSectionCard(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              user.displayName ?? user.username,
                                              style: const TextStyle(
                                                fontSize: 26,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            Text(
                                              '@${user.username}',
                                              style: const TextStyle(
                                                color: Colors.grey,
                                              ),
                                            ),
                                            const SizedBox(height: 18),
                                            detail(
                                              context.tr('first_name'),
                                              user.firstName,
                                            ),
                                            detail(
                                              context.tr('last_name'),
                                              user.lastName,
                                            ),
                                            detail(
                                              context.tr('birthday'),
                                              formatDate(user.birthDate),
                                            ),
                                            detail(
                                              context.tr('city'),
                                              user.city,
                                            ),
                                            detail(
                                              context.tr('country'),
                                              user.country,
                                            ),
                                            detail(
                                              context.tr('gender'),
                                              user.gender,
                                            ),
                                            fullScreenCallPermissionBlock(),
                                          ],
                                        ),
                                      ),
                                      languageBlock(),
                                      friendsBlock(),
                                      photosBlock(),
                                      postsHeader(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (posts.isNotEmpty)
                            ...posts.map(
                              (post) => PostCard(
                                post: post,
                                canManage: true,
                                onChanged: loadProfileExtra,
                              ),
                            ),
                          const SizedBox(height: 30),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
