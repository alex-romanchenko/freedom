import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/conversation_model.dart';
import '../models/friend_model.dart';
import '../models/group_info_model.dart';
import '../services/friend_service.dart';
import '../services/group_service.dart';
import '../services/chat_service.dart';
import '../services/audio_playback_service.dart';
import '../utils/identity_colors.dart';
import '../widgets/audio_message_player.dart';
import '../widgets/cached_media.dart';
import '../widgets/global_audio_mini_player.dart';
import '../widgets/video_message_preview.dart';
import 'user_profile_screen.dart';
import 'image_view_screen.dart';
import 'video_view_screen.dart';

class GroupInfoScreen extends StatefulWidget {
  final ConversationModel conversation;
  final Set<String> onlineUsers;

  const GroupInfoScreen({
    super.key,
    required this.conversation,
    required this.onlineUsers,
  });

  @override
  State<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends State<GroupInfoScreen> {
  final service = GroupService();
  final chatService = ChatService();
  final picker = ImagePicker();
  final nameController = TextEditingController();

  GroupInfoModel? group;
  int? currentUserId;
  bool loading = true;
  bool editing = false;
  bool savingName = false;
  bool savingAvatar = false;
  bool updatingNotifications = false;
  List<Map<String, dynamic>> attachments = const [];

  bool get isAdmin {
    if (group == null || currentUserId == null) return false;
    return group!.adminId == currentUserId ||
        group!.members.any(
          (member) =>
              member.id == currentUserId &&
              member.role?.toLowerCase() == 'admin',
        );
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final results = await Future.wait([
      service.getGroupInfo(widget.conversation.id),
      chatService.getConversationAttachments(widget.conversation.id),
    ]);
    final data = results[0] as GroupInfoModel;

    if (!mounted) return;

    setState(() {
      currentUserId = int.tryParse(prefs.getString('userId') ?? '');
      group = data;
      attachments = results[1] as List<Map<String, dynamic>>;
      nameController.text = data.groupName;
      loading = false;
    });
  }

  Future<void> renameGroup() async {
    final name = nameController.text.trim();
    if (name.isEmpty || savingName || group == null) return;

    setState(() {
      savingName = true;
    });

    try {
      final newName = await service.renameGroup(group!.id, name);
      setState(() {
        group = copyGroup(group!, groupName: newName);
        nameController.text = newName;
      });
    } catch (e) {
      showError(e);
    } finally {
      if (mounted) {
        setState(() {
          savingName = false;
        });
      }
    }
  }

  Future<void> changeAvatar() async {
    if (!isAdmin || !editing || savingAvatar || group == null) return;

    final file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 80,
    );
    if (file == null) return;

    setState(() {
      savingAvatar = true;
    });

    try {
      final avatar = await service.updateAvatar(group!.id, file.path);
      setState(() {
        group = copyGroup(group!, groupAvatar: avatar);
      });
    } catch (e) {
      showError(e);
    } finally {
      if (mounted) {
        setState(() {
          savingAvatar = false;
        });
      }
    }
  }

  Future<void> removeMember(GroupMemberModel member) async {
    if (group == null) return;

    try {
      await service.removeMember(group!.id, member.id);
      await load();
    } catch (e) {
      showError(e);
    }
  }

  Future<void> confirmLeaveOrDelete() async {
    if (group == null) return;

    final action = isAdmin ? 'delete' : 'leave';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('logout_question')),
        content: Text(
          isAdmin
              ? context.tr('delete_group_confirm')
              : context.tr('leave_group_confirm'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              action == 'delete' ? context.tr('delete') : context.tr('leave'),
            ),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      if (isAdmin) {
        await service.deleteGroup(group!.id);
      } else {
        await service.leaveGroup(group!.id);
      }

      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      showError(e);
    }
  }

  void showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }

  GroupInfoModel copyGroup(
    GroupInfoModel source, {
    String? groupName,
    String? groupAvatar,
    bool? notificationsMuted,
  }) {
    return GroupInfoModel(
      id: source.id,
      groupName: groupName ?? source.groupName,
      groupAvatar: groupAvatar ?? source.groupAvatar,
      adminId: source.adminId,
      members: source.members,
      notificationsMuted: notificationsMuted ?? source.notificationsMuted,
    );
  }

  Future<void> updateNotificationsMuted(bool muted) async {
    if (group == null || updatingNotifications) return;

    final previous = group!;
    setState(() {
      updatingNotifications = true;
      group = copyGroup(previous, notificationsMuted: muted);
    });

    try {
      final saved = await service.setNotificationsMuted(previous.id, muted);
      if (!mounted) return;
      setState(() {
        group = copyGroup(group!, notificationsMuted: saved);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        group = previous;
      });
      showError(context.tr('group_notifications_update_failed'));
    } finally {
      if (mounted) {
        setState(() {
          updatingNotifications = false;
        });
      }
    }
  }

  String notificationActionLabel(bool muted) {
    switch (AppLanguageScope.of(context).code) {
      case 'uk':
        return muted
            ? '\u{0423}\u{0432}\u{0456}\u{043c}\u{043a}\u{043d}\u{0443}\u{0442}\u{0438}'
            : '\u{0412}\u{0438}\u{043c}\u{043a}\u{043d}\u{0443}\u{0442}\u{0438}';
      case 'ru':
        return muted
            ? '\u{0412}\u{043a}\u{043b}\u{044e}\u{0447}\u{0438}\u{0442}\u{044c}'
            : '\u{041e}\u{0442}\u{043a}\u{043b}\u{044e}\u{0447}\u{0438}\u{0442}\u{044c}';
      default:
        return muted ? 'Enable' : 'Disable';
    }
  }

  List<GroupMemberModel> sortedMembers() {
    final items = <GroupMemberModel>[
      ...(group?.members ?? <GroupMemberModel>[]),
    ];
    items.sort((a, b) {
      final aOnline = widget.onlineUsers.contains(a.id.toString());
      final bOnline = widget.onlineUsers.contains(b.id.toString());

      if (aOnline && !bOnline) return -1;
      if (!aOnline && bOnline) return 1;

      return (a.displayName ?? '').compareTo(b.displayName ?? '');
    });

    return items;
  }

  Future<void> showAddMembersSheet() async {
    if (group == null) return;

    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => AddGroupMembersSheet(group: group!),
    );

    if (added == true) {
      await load();
    }
  }

  Widget buildAvatar(String? avatar, String fallback, {double radius = 24}) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: IdentityColors.avatarBackground(fallback),
      foregroundColor: IdentityColors.avatarForeground,
      backgroundImage: avatar != null
          ? cachedImageProvider(ApiConfig.fileUrl(avatar))
          : null,
      child: avatar == null
          ? Text(
              fallback.isEmpty ? '?' : fallback[0].toUpperCase(),
              style: const TextStyle(
                color: IdentityColors.avatarForeground,
                fontWeight: FontWeight.w700,
              ),
            )
          : null,
    );
  }

  Widget buildHeader() {
    final item = group!;

    return Column(
      children: [
        const SizedBox(height: 18),
        GestureDetector(
          onTap: changeAvatar,
          child: Stack(
            alignment: Alignment.center,
            children: [
              buildAvatar(item.groupAvatar, item.groupName, radius: 54),
              if (isAdmin && editing)
                Container(
                  width: 108,
                  height: 108,
                  decoration: BoxDecoration(
                    color: Colors.black45,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: savingAvatar
                      ? const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      : const Icon(
                          Icons.photo_camera_outlined,
                          color: Colors.white,
                          size: 32,
                        ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (editing)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: nameController,
                    decoration: InputDecoration(
                      hintText: context.tr('group_name'),
                      filled: true,
                      fillColor: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xff1a1a1a)
                          : const Color(0xfff1f5f9),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: savingName ? null : renameGroup,
                  child: savingName
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(context.tr('save')),
                ),
              ],
            ),
          )
        else
          Text(
            item.groupName,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
        const SizedBox(height: 4),
        Text(
          '${item.members.length} ${context.tr('members')}',
          style: TextStyle(
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.6),
          ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  Widget buildGroupAction({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    final foreground = color ?? Theme.of(context).colorScheme.onSurface;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: SizedBox(
        height: 82,
        child: FilledButton.tonal(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            foregroundColor: foreground,
            backgroundColor: isDark
                ? const Color(0xff252525)
                : const Color(0xffeeeeF1),
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(22)),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 27),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: const TextScaler.linear(1),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildMember(GroupMemberModel member) {
    final online = widget.onlineUsers.contains(member.id.toString());
    final memberIsAdmin = member.id == group!.adminId;
    final name = member.displayName ?? member.username ?? 'User';

    return ListTile(
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          buildAvatar(member.avatar, name),
          if (online)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: const Color(0xff22c55e),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).colorScheme.surface,
                    width: 2,
                  ),
                ),
              ),
            ),
        ],
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                color: IdentityColors.nameColor(
                  context,
                  member.username ?? name,
                ),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (memberIsAdmin)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xff242424)
                    : const Color(0xffe0f2fe),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                context.tr('admin'),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
        ],
      ),
      subtitle: Text(
        online ? context.tr('online') : context.tr('offline'),
        style: TextStyle(
          color: online
              ? const Color(0xff16a34a)
              : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
        ),
      ),
      trailing: isAdmin && editing && !memberIsAdmin
          ? TextButton(
              onPressed: () => removeMember(member),
              child: Text(context.tr('remove')),
            )
          : null,
      onTap: member.username == null
          ? null
          : () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => UserProfileScreen(username: member.username!),
                ),
              );
            },
    );
  }

  List<Map<String, dynamic>> attachmentsFor(int tab) {
    return attachments.where((item) {
      final mime = item['file_mime']?.toString() ?? '';
      final image = item['image']?.toString() ?? '';
      final isGif = image.toLowerCase().split('?').first.endsWith('.gif');
      return switch (tab) {
        1 =>
          (image.isNotEmpty && !isGif) ||
              item['video']?.toString().isNotEmpty == true,
        2 =>
          item['file']?.toString().isNotEmpty == true &&
              !mime.startsWith('audio/'),
        3 =>
          item['file']?.toString().isNotEmpty == true &&
              mime.startsWith('audio/'),
        4 => item['audio']?.toString().isNotEmpty == true,
        _ => false,
      };
    }).toList();
  }

  String emptyAttachmentsText() => switch (AppLanguageScope.of(context).code) {
    'uk' => 'У чаті ще немає таких файлів',
    'ru' => 'В чате ещё нет таких файлов',
    _ => 'There are no such files in this chat yet',
  };

  String localized(String uk, String ru, String en) =>
      switch (AppLanguageScope.of(context).code) {
        'uk' => uk,
        'ru' => ru,
        _ => en,
      };

  Widget buildTabContent(int tab) {
    if (tab == 0) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (isAdmin)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
              child: SizedBox(
                height: 58,
                child: FilledButton.tonalIcon(
                  onPressed: showAddMembersSheet,
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  label: Text(context.tr('add_members')),
                  style: FilledButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    backgroundColor:
                        Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xff252525)
                        : const Color(0xffeeeeF1),
                    foregroundColor: Theme.of(context).colorScheme.onSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Text(
              context.tr('members_title'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          ...sortedMembers().map(buildMember),
        ],
      );
    }

    final items = attachmentsFor(tab);
    if (items.isEmpty) {
      return Center(child: Text(emptyAttachmentsText()));
    }

    if (tab == 1) {
      return GridView.builder(
        padding: const EdgeInsets.all(3),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 3,
          crossAxisSpacing: 3,
        ),
        itemCount: items.length,
        itemBuilder: (_, index) {
          final item = items[index];
          final video = item['video']?.toString();
          final image = item['image']?.toString();
          final path = video ?? image ?? '';
          final url = ApiConfig.fileUrl(path);
          return ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: video != null
                ? VideoMessagePreview(
                    videoUrl: url,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => VideoViewScreen(videoUrl: url),
                      ),
                    ),
                    maxWidth: 160,
                    maxHeight: 160,
                    fillAvailableSpace: true,
                  )
                : InkWell(
                    onTap: () => Navigator.push(
                      context,
                      ImageViewScreen.route(ImageViewScreen(imageUrl: url)),
                    ),
                    child: CachedAppImage(imageUrl: url, fit: BoxFit.cover),
                  ),
          );
        },
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: items.length,
      itemBuilder: (_, index) {
        final item = items[index];
        final isMusic = tab == 3;
        final isVoice = tab == 4;
        final path = isVoice ? item['audio'] : item['file'];
        final url = ApiConfig.fileUrl(path?.toString() ?? '');
        final name = item['file_name']?.toString().trim();
        if (isMusic || isVoice) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: AudioMessagePlayer(
              audioUrl: url,
              duration: int.tryParse('${item['audio_duration'] ?? 0}') ?? 0,
              isMine: false,
              createdAt:
                  DateTime.tryParse('${item['created_at'] ?? ''}')?.toLocal() ??
                  DateTime.now(),
              status: 'read',
              messageId: int.tryParse('${item['id'] ?? 0}'),
              conversationId: widget.conversation.id,
              isMusic: isMusic,
              title: isMusic
                  ? (name?.isNotEmpty == true ? name : context.tr('music'))
                  : null,
              onPrepareMusic: isMusic
                  ? () {
                      AudioPlaybackService.instance.setPlaylist(
                        attachmentsFor(3).map((attachment) {
                          final fileName = attachment['file_name']?.toString();
                          return MusicTrack(
                            messageId:
                                int.tryParse('${attachment['id'] ?? 0}') ?? 0,
                            conversationId: widget.conversation.id,
                            url: ApiConfig.fileUrl(
                              attachment['file']?.toString() ?? '',
                            ),
                            title: fileName?.trim().isNotEmpty == true
                                ? fileName!.trim()
                                : context.tr('music'),
                            duration:
                                int.tryParse(
                                  '${attachment['audio_duration'] ?? 0}',
                                ) ??
                                0,
                            createdAt:
                                DateTime.tryParse(
                                  '${attachment['created_at'] ?? ''}',
                                )?.toLocal() ??
                                DateTime.now(),
                            senderName:
                                attachment['display_name']?.toString() ??
                                attachment['username']?.toString(),
                            senderAvatarUrl: ApiConfig.fileUrl(
                              attachment['avatar']?.toString(),
                            ),
                          );
                        }).toList(),
                      );
                      return Future.value();
                    }
                  : null,
            ),
          );
        }
        return ListTile(
          leading: const Icon(Icons.insert_drive_file_outlined),
          title: Text(name?.isNotEmpty == true ? name! : context.tr('files')),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          if (isAdmin)
            IconButton(
              tooltip: editing ? context.tr('done') : context.tr('edit'),
              onPressed: () {
                setState(() {
                  editing = !editing;
                });
              },
              icon: Icon(
                editing ? Icons.check_rounded : Icons.edit_rounded,
                size: 28,
              ),
            ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : DefaultTabController(
              length: 5,
              child: Column(
                children: [
                  buildHeader(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Row(
                      children: [
                        buildGroupAction(
                          icon: Icons.chat_bubble_outline_rounded,
                          label: context.tr('write_message'),
                          onPressed: () => Navigator.pop(context),
                        ),
                        const SizedBox(width: 10),
                        buildGroupAction(
                          icon: group!.notificationsMuted
                              ? Icons.notifications_off_outlined
                              : Icons.notifications_outlined,
                          label: notificationActionLabel(
                            group!.notificationsMuted,
                          ),
                          onPressed: updatingNotifications
                              ? null
                              : () => updateNotificationsMuted(
                                  !group!.notificationsMuted,
                                ),
                        ),
                        const SizedBox(width: 10),
                        buildGroupAction(
                          icon: isAdmin
                              ? Icons.delete_outline_rounded
                              : Icons.logout_rounded,
                          label: isAdmin
                              ? context.tr('delete')
                              : context.tr('leave'),
                          color: Colors.red,
                          onPressed: confirmLeaveOrDelete,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    color: Theme.of(context).colorScheme.surface,
                    child: TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      dividerColor: Colors.transparent,
                      indicatorColor: const Color(0xff257fb0),
                      labelColor: const Color(0xff257fb0),
                      unselectedLabelColor: Colors.grey,
                      tabs: [
                        Tab(
                          text: localized('Учасники', 'Участники', 'Members'),
                        ),
                        Tab(text: localized('Медіа', 'Медиа', 'Media')),
                        Tab(text: localized('Файли', 'Файлы', 'Files')),
                        Tab(text: localized('Музика', 'Музыка', 'Music')),
                        Tab(text: localized('Голосові', 'Голосовые', 'Voice')),
                      ],
                    ),
                  ),
                  const GlobalAudioMiniPlayer(),
                  Expanded(
                    child: TabBarView(
                      children: List.generate(5, buildTabContent),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class AddGroupMembersSheet extends StatefulWidget {
  final GroupInfoModel group;

  const AddGroupMembersSheet({super.key, required this.group});

  @override
  State<AddGroupMembersSheet> createState() => _AddGroupMembersSheetState();
}

class _AddGroupMembersSheetState extends State<AddGroupMembersSheet> {
  final searchController = TextEditingController();
  final selectedUsers = <FriendModel>[];

  late Future<List<FriendModel>> friendsFuture;
  String search = '';
  bool saving = false;

  @override
  void initState() {
    super.initState();
    friendsFuture = loadAvailableFriends();
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<List<FriendModel>> loadAvailableFriends() async {
    final friends = await FriendService().getFriends();
    final memberIds = widget.group.members.map((item) => item.id).toSet();

    return friends.where((friend) => !memberIds.contains(friend.id)).toList();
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

  Future<void> addMembers() async {
    if (selectedUsers.isEmpty || saving) return;

    setState(() {
      saving = true;
    });

    try {
      await GroupService().addMembers(
        widget.group.id,
        selectedUsers.map((user) => user.id).toList(),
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

  Widget buildAvatar(FriendModel user) {
    final name = user.displayName ?? user.username ?? '?';

    return CircleAvatar(
      backgroundColor: IdentityColors.avatarBackground(user.username ?? name),
      foregroundColor: IdentityColors.avatarForeground,
      backgroundImage: user.avatar != null
          ? cachedImageProvider(ApiConfig.fileUrl(user.avatar))
          : null,
      child: user.avatar == null
          ? Text(
              name[0].toUpperCase(),
              style: const TextStyle(
                color: IdentityColors.avatarForeground,
                fontWeight: FontWeight.w700,
              ),
            )
          : null,
    );
  }

  Widget buildSelectedUsersWrap() {
    if (selectedUsers.isEmpty) return const SizedBox.shrink();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 188),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: selectedUsers.map((user) {
            final name = user.displayName ?? user.username ?? 'User';

            return ActionChip(
              avatar: buildAvatar(user),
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

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      child: Material(
        color: colors.surface,
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.86,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Text(
                        context.tr('add_members'),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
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
                    fillColor: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xff1a1a1a)
                        : const Color(0xfff8fafc),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff2a2a2a)
                            : const Color(0xffd9e1ea),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff3a3a3a)
                            : const Color(0xff2f80ed).withValues(alpha: 0.55),
                      ),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff2a2a2a)
                            : const Color(0xffd9e1ea),
                      ),
                    ),
                  ),
                ),
              ),
              buildSelectedUsersWrap(),
              Padding(
                padding: const EdgeInsets.all(14),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: selectedUsers.isEmpty || saving
                        ? null
                        : addMembers,
                    child: saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(context.tr('add')),
                  ),
                ),
              ),
              Expanded(
                child: FutureBuilder<List<FriendModel>>(
                  future: friendsFuture,
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    final friends = (snapshot.data ?? []).where((user) {
                      final value =
                          '${user.displayName ?? ''} ${user.username ?? ''}'
                              .toLowerCase();
                      return value.contains(search.toLowerCase());
                    }).toList();

                    if (friends.isEmpty) {
                      return Center(
                        child: Text(context.tr('no_friends_to_add')),
                      );
                    }

                    final allSelected = friends.every(isSelected);

                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: friends.isEmpty
                                  ? null
                                  : () => toggleAllUsers(friends),
                              icon: Icon(
                                allSelected
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                              ),
                              label: Text(context.tr('select_all')),
                            ),
                          ),
                        ),
                        Expanded(
                          child: ListView.separated(
                            itemCount: friends.length,
                            separatorBuilder: (context, _) => Divider(
                              height: 1,
                              color:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? const Color(0xff292929)
                                  : const Color(0xffe5e7eb),
                            ),
                            itemBuilder: (context, index) {
                              final user = friends[index];
                              final checked = isSelected(user);

                              return ListTile(
                                leading: buildAvatar(user),
                                title: Text(
                                  user.displayName ?? user.username ?? 'User',
                                ),
                                subtitle: Text('@${user.username ?? ''}'),
                                trailing: Icon(
                                  checked
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked,
                                  color: checked
                                      ? const Color(0xff22c55e)
                                      : Theme.of(context).colorScheme.onSurface
                                            .withValues(alpha: 0.4),
                                ),
                                onTap: () => toggleUser(user),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
