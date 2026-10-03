import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/friend_model.dart';
import '../services/friend_service.dart';
import '../utils/identity_colors.dart';
import '../services/group_service.dart';
import '../theme/app_colors.dart';
import '../widgets/cached_media.dart';

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final searchController = TextEditingController();
  final nameController = TextEditingController();
  final picker = ImagePicker();

  late Future<List<FriendModel>> friendsFuture;

  int step = 1;
  String search = '';
  String? avatarPath;
  bool saving = false;
  List<FriendModel> selectedUsers = [];

  @override
  void initState() {
    super.initState();
    friendsFuture = FriendService().getFriends();
  }

  @override
  void dispose() {
    searchController.dispose();
    nameController.dispose();
    super.dispose();
  }

  bool isSelected(FriendModel user) {
    return selectedUsers.any((item) => item.id == user.id);
  }

  void toggleUser(FriendModel user) {
    setState(() {
      if (isSelected(user)) {
        selectedUsers.removeWhere((item) => item.id == user.id);
      } else {
        selectedUsers.add(user);
      }
    });
  }

  void toggleAllUsers(List<FriendModel> users) {
    setState(() {
      final allSelected = users.every(isSelected);
      if (allSelected) {
        selectedUsers.removeWhere(
          (selected) => users.any((user) => user.id == selected.id),
        );
      } else {
        for (final user in users) {
          if (!isSelected(user)) {
            selectedUsers.add(user);
          }
        }
      }
    });
  }

  Future<void> pickAvatar() async {
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 80,
    );
    if (file == null) return;

    setState(() {
      avatarPath = file.path;
    });
  }

  Future<void> createGroup() async {
    final name = nameController.text.trim();
    if (name.isEmpty || selectedUsers.isEmpty || saving) return;

    setState(() {
      saving = true;
    });

    try {
      await GroupService().createGroup(
        name: name,
        memberIds: selectedUsers.map((user) => user.id).toList(),
        avatarPath: avatarPath,
      );

      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) {
        setState(() {
          saving = false;
        });
      }
    }
  }

  Widget buildAvatar(FriendModel user, {double radius = 22}) {
    final name = user.displayName ?? user.username ?? '?';
    final identityKey = user.username ?? user.id.toString();
    final avatarUrl = ApiConfig.fileUrl(user.avatar);

    return CircleAvatar(
      radius: radius,
      backgroundColor: IdentityColors.avatarBackground(identityKey),
      foregroundColor: IdentityColors.avatarForeground,
      backgroundImage: cachedImageProvider(avatarUrl),
      child: avatarUrl.isEmpty ? Text(name[0].toUpperCase()) : null,
    );
  }

  Widget buildSelectedUsersRow() {
    if (selectedUsers.isEmpty) return const SizedBox.shrink();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 188),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: selectedUsers.map((user) {
            final name = user.displayName ?? user.username ?? 'User';

            return ActionChip(
              avatar: buildAvatar(user, radius: 14),
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 132),
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              onPressed: () => toggleUser(user),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget buildSelectMembersStep(List<FriendModel> friends) {
    final filtered = friends.where((user) {
      final value = '${user.displayName ?? ''} ${user.username ?? ''}'
          .toLowerCase();
      return value.contains(search.toLowerCase());
    }).toList();
    final allFilteredSelected =
        filtered.isNotEmpty && filtered.every(isSelected);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      children: [
        buildSelectedUsersRow(),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: TextField(
            controller: searchController,
            onChanged: (value) {
              setState(() {
                search = value;
              });
            },
            decoration: InputDecoration(
              hintText: context.tr('who_to_add'),
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: isDark
                  ? const Color(0xff1a1a1a)
                  : const Color(0xfff8fafc),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: isDark
                      ? const Color(0xff2a2a2a)
                      : const Color(0xffd9e1ea),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: isDark
                      ? const Color(0xff3a3a3a)
                      : AppColors.primary.withValues(alpha: 0.55),
                ),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: isDark
                      ? const Color(0xff2a2a2a)
                      : const Color(0xffd9e1ea),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark ? null : AppColors.primary,
                foregroundColor: isDark ? null : Colors.white,
                disabledBackgroundColor: isDark
                    ? null
                    : const Color(0xffdbe4ee),
                disabledForegroundColor: isDark
                    ? null
                    : const Color(0xff8a97a8),
              ),
              onPressed: selectedUsers.isEmpty
                  ? null
                  : () {
                      setState(() {
                        step = 2;
                      });
                    },
              child: Text(context.tr('next')),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: filtered.isEmpty
                  ? null
                  : () => toggleAllUsers(filtered),
              icon: Icon(
                allFilteredSelected
                    ? Icons.check_circle
                    : Icons.radio_button_unchecked,
              ),
              label: Text(context.tr('select_all')),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.separated(
            itemCount: filtered.length,
            separatorBuilder: (context, _) => Divider(
              height: 1,
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xff292929)
                  : const Color(0xffe5e7eb),
            ),
            itemBuilder: (context, index) {
              final user = filtered[index];
              final checked = isSelected(user);

              return ListTile(
                leading: buildAvatar(user),
                title: Text(user.displayName ?? user.username ?? 'User'),
                subtitle: Text('@${user.username ?? ''}'),
                trailing: Icon(
                  checked ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: checked
                      ? const Color(0xff22c55e)
                      : Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.4),
                ),
                onTap: () => toggleUser(user),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget buildDetailsStep() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: GestureDetector(
            onTap: pickAvatar,
            child: CircleAvatar(
              radius: 54,
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xff292929)
                  : const Color(0xffdbe4ee),
              backgroundImage: avatarPath != null
                  ? FileImage(File(avatarPath!))
                  : null,
              child: avatarPath == null
                  ? Icon(
                      Icons.photo_camera_outlined,
                      size: 34,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xfff1f1f1)
                          : const Color(0xff334155),
                    )
                  : null,
            ),
          ),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: nameController,
          decoration: InputDecoration(
            hintText: context.tr('group_name'),
            filled: true,
            fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '${selectedUsers.length} ${context.tr('members')}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        ...selectedUsers.map((user) {
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: buildAvatar(user),
            title: Text(user.displayName ?? user.username ?? 'User'),
          );
        }),
        const SizedBox(height: 20),
        ElevatedButton(
          onPressed: saving ? null : createGroup,
          child: saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(context.tr('create')),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text(
          step == 1 ? context.tr('new_group') : context.tr('group_details'),
        ),
        leading: IconButton(
          icon: Icon(step == 1 ? Icons.close : Icons.arrow_back),
          onPressed: () {
            if (step == 1) {
              Navigator.pop(context);
            } else {
              setState(() {
                step = 1;
              });
            }
          },
        ),
      ),
      body: FutureBuilder<List<FriendModel>>(
        future: friendsFuture,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final friends = snapshot.data ?? [];
          if (friends.isEmpty) {
            return Center(child: Text(context.tr('no_friends_to_add')));
          }

          return step == 1
              ? buildSelectMembersStep(friends)
              : buildDetailsStep();
        },
      ),
    );
  }
}
