import 'package:flutter/material.dart';
import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/conversation_model.dart';
import '../services/chat_service.dart';
import '../services/friend_service.dart';
import '../services/native_file_actions.dart';
import '../services/audio_playback_service.dart';
import '../services/safety_service.dart';
import '../services/system_ui_service.dart';
import '../utils/identity_colors.dart';
import '../widgets/cached_media.dart';
import '../widgets/audio_message_player.dart';
import '../widgets/global_audio_mini_player.dart';
import '../widgets/video_message_preview.dart';
import '../widgets/report_content_sheet.dart';
import 'image_view_screen.dart';
import 'user_profile_screen.dart';
import 'video_view_screen.dart';

class ContactInfoScreen extends StatefulWidget {
  final ConversationModel conversation;
  final bool isOnline;
  final DateTime? lastSeen;
  final Future<void> Function(bool video) onCall;

  const ContactInfoScreen({
    super.key,
    required this.conversation,
    required this.isOnline,
    this.lastSeen,
    required this.onCall,
  });

  @override
  State<ContactInfoScreen> createState() => _ContactInfoScreenState();
}

class _ContactInfoScreenState extends State<ContactInfoScreen>
    with SingleTickerProviderStateMixin {
  final chatService = ChatService();
  List<Map<String, dynamic>> attachments = const [];
  bool loading = true;
  bool muted = false;

  String get name =>
      widget.conversation.displayName ?? widget.conversation.username ?? '—';
  String get identity => widget.conversation.username ?? name;
  int? get userId => widget.conversation.userId;
  bool get isSaved => widget.conversation.isSaved;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final results = await Future.wait([
      chatService.getConversationAttachments(widget.conversation.id),
      chatService.getNotificationsMuted(widget.conversation.id),
    ]);
    if (!mounted) return;
    setState(() {
      attachments = results[0] as List<Map<String, dynamic>>;
      muted = results[1] as bool;
      loading = false;
    });
  }

  Future<void> toggleMute() async {
    final next = !muted;
    setState(() => muted = next);
    try {
      final saved = await chatService.setNotificationsMuted(
        widget.conversation.id,
        next,
      );
      if (mounted) setState(() => muted = saved);
    } catch (_) {
      if (mounted) setState(() => muted = !next);
    }
  }

  String text(String uk, String ru, String en) {
    switch (AppLanguageScope.of(context).code) {
      case 'uk':
        return uk;
      case 'ru':
        return ru;
      default:
        return en;
    }
  }

  String statusText() {
    if (widget.isOnline) return context.tr('online');
    final value = widget.lastSeen?.toLocal();
    if (value == null) return '';
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return text(
      'Був(ла) в мережі $day.$month о $hour:$minute',
      'Был(а) в сети $day.$month в $hour:$minute',
      'Last seen $day.$month at $hour:$minute',
    );
  }

  List<Map<String, dynamic>> attachmentsFor(int tab) {
    return attachments.where((item) {
      final fileMime = item['file_mime']?.toString() ?? '';
      final image = item['image']?.toString() ?? '';
      final isGif = image.toLowerCase().split('?').first.endsWith('.gif');
      if (tab == 0) {
        return (image.isNotEmpty && !isGif) || item['video'] != null;
      }
      if (tab == 1) {
        return item['file'] != null && !fileMime.startsWith('audio/');
      }
      if (tab == 2) {
        return item['file'] != null && fileMime.startsWith('audio/');
      }
      return item['audio'] != null;
    }).toList();
  }

  MusicTrack musicTrack(Map<String, dynamic> item) {
    final path = item['file']?.toString() ?? '';
    final title = item['file_name']?.toString().trim();
    return MusicTrack(
      messageId: int.tryParse('${item['id'] ?? 0}') ?? 0,
      conversationId: widget.conversation.id,
      url: ApiConfig.fileUrl(path),
      title: title?.isNotEmpty == true
          ? title!
          : text('Музика', 'Музыка', 'Music'),
      duration: int.tryParse('${item['audio_duration'] ?? 0}') ?? 0,
      createdAt:
          DateTime.tryParse('${item['created_at'] ?? ''}')?.toLocal() ??
          DateTime.now(),
      senderName:
          widget.conversation.displayName ?? widget.conversation.username,
      senderAvatarUrl: ApiConfig.fileUrl(widget.conversation.avatar),
    );
  }

  Future<void> playMusic(Map<String, dynamic> item) async {
    final service = AudioPlaybackService.instance;
    final track = musicTrack(item);
    service.setPlaylist(
      attachmentsFor(2).map(musicTrack).toList(),
      source: MusicQueueSource.chat,
    );
    await service.toggleTrack(track, source: MusicQueueSource.chat);
  }

  Map<String, int> chatTarget(Map<String, dynamic> item) => {
    'messageId': int.tryParse('${item['id'] ?? 0}') ?? 0,
    'createdAtMs':
        DateTime.tryParse(
          '${item['created_at'] ?? ''}',
        )?.toUtc().millisecondsSinceEpoch ??
        0,
  };

  Future<bool> confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
        final colors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xff171717) : Colors.white,
          surfaceTintColor: isDark ? const Color(0xff171717) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Text(
            context.tr('delete'),
            style: TextStyle(
              color: colors.onSurface,
              fontWeight: FontWeight.w800,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurface.withValues(alpha: 0.68),
              ),
              child: Text(context.tr('cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: isDark
                    ? const Color(0xff2a1719)
                    : const Color(0xfffff1f2),
                foregroundColor: Colors.red,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.tr('delete')),
            ),
          ],
        );
      },
    );
    return confirmed == true;
  }

  Future<void> forwardAttachment(Map<String, dynamic> item) async {
    final conversations = await chatService.getConversations();
    if (!mounted) return;
    final target = await showDialog<ConversationModel>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          width: 330,
          constraints: const BoxConstraints(maxHeight: 500),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(dialogContext).colorScheme.surface,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text('Переслати', 'Переслать', 'Forward'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: ListView(
                  children: conversations
                      .where((item) => item.id != widget.conversation.id)
                      .map((conversation) {
                        final avatar = conversation.avatar == null
                            ? null
                            : ApiConfig.fileUrl(conversation.avatar);
                        final label =
                            conversation.displayName ??
                            conversation.username ??
                            'Chat';
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: IdentityColors.avatarBackground(
                              label,
                            ),
                            foregroundImage: cachedImageProvider(avatar),
                            child: avatar == null
                                ? Text(
                                    label.isEmpty
                                        ? '?'
                                        : label[0].toUpperCase(),
                                  )
                                : null,
                          ),
                          title: Text(label),
                          subtitle: Text(
                            conversation.isGroup
                                ? text('Група', 'Группа', 'Group')
                                : text('Чат', 'Чат', 'Chat'),
                          ),
                          onTap: () =>
                              Navigator.pop(dialogContext, conversation),
                        );
                      })
                      .toList(),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(context.tr('cancel')),
              ),
            ],
          ),
        ),
      ),
    );
    if (target == null) return;
    await chatService.forwardMessageId(
      conversation: target,
      messageId: int.tryParse('${item['id'] ?? 0}') ?? 0,
    );
  }

  Future<void> handleAttachmentOption(
    String selected,
    Map<String, dynamic> item,
    String url,
  ) async {
    if (selected == 'forward') await forwardAttachment(item);
    if (selected == 'share') await NativeFileActions.shareText(url);
    if (selected == 'chat' && mounted) Navigator.pop(context, chatTarget(item));
    if (selected == 'delete') {
      if (!await confirmDelete()) return;
      await chatService.deleteMessage(int.tryParse('${item['id'] ?? 0}') ?? 0);
      await load();
    }
  }

  Widget attachmentOptionsButton(Map<String, dynamic> item, String url) {
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onSurface;
    final menuColor = theme.brightness == Brightness.dark
        ? const Color(0xff242424)
        : Colors.white;
    return PopupMenuButton<String>(
      tooltip: text('Опції', 'Опции', 'Options'),
      color: menuColor,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      icon: Icon(Icons.more_vert, color: foreground),
      onSelected: (selected) => handleAttachmentOption(selected, item, url),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'forward',
          child: Row(
            children: [
              Icon(Icons.send_outlined, color: foreground),
              const SizedBox(width: 12),
              Text(context.tr('forward'), style: TextStyle(color: foreground)),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'share',
          child: Row(
            children: [
              Icon(Icons.share_outlined, color: foreground),
              const SizedBox(width: 12),
              Text(context.tr('share'), style: TextStyle(color: foreground)),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'chat',
          child: Row(
            children: [
              Icon(Icons.visibility_outlined, color: foreground),
              const SizedBox(width: 12),
              Text(
                text('Показати в чаті', 'Показать в чате', 'Show in chat'),
                style: TextStyle(color: foreground),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              const Icon(Icons.delete_outline, color: Colors.red),
              const SizedBox(width: 12),
              Text(
                context.tr('delete'),
                style: const TextStyle(color: Colors.red),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> openImageGallery(String selectedUrl) async {
    final imageItems = attachments
        .where((item) => item['image']?.toString().isNotEmpty == true)
        .toList();
    final images = imageItems
        .map((item) => ApiConfig.fileUrl(item['image'].toString()))
        .toList();
    if (!images.contains(selectedUrl)) images.add(selectedUrl);
    final messageIds = <String, int>{
      for (final item in imageItems)
        ApiConfig.fileUrl(item['image'].toString()):
            int.tryParse('${item['id'] ?? 0}') ?? 0,
    };
    final createdAtMs = <String, int>{
      for (final item in imageItems)
        ApiConfig.fileUrl(item['image'].toString()):
            DateTime.tryParse(
              '${item['created_at'] ?? ''}',
            )?.toUtc().millisecondsSinceEpoch ??
            0,
    };
    if (!mounted) return;
    final index = images.indexOf(selectedUrl);
    Navigator.of(context, rootNavigator: true).push(
      ImageViewScreen.route(
        ImageViewScreen(
          imageUrl: selectedUrl,
          imageUrls: images,
          initialIndex: index < 0 ? 0 : index,
          messageIds: messageIds,
          createdAtMs: createdAtMs,
          onShowInChat: (target) => Navigator.pop(context, target),
          onForward: (messageId) {
            final item = imageItems.firstWhere(
              (value) => int.tryParse('${value['id'] ?? 0}') == messageId,
            );
            return forwardAttachment(item);
          },
          onDelete: (messageId) async {
            if (!await confirmDelete()) return false;
            await chatService.deleteMessage(messageId);
            await load();
            return true;
          },
        ),
      ),
    );
  }

  Future<void> handleAction(String selected) async {
    if (!mounted) return;
    if (selected == 'profile') {
      final username = widget.conversation.username;
      if (username == null || username.isEmpty) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => UserProfileScreen(username: username),
        ),
      );
      return;
    }
    if (userId == null) return;
    if (selected == 'remove') {
      await FriendService().unfollowUser(userId!);
      if (mounted) Navigator.pop(context, true);
    } else if (selected == 'block') {
      await SafetyService().blockUser(userId!);
      if (mounted) Navigator.pop(context, true);
    } else if (selected == 'report') {
      await showReportContentSheet(
        context,
        entityType: 'user',
        entityId: userId!,
        reportedUserId: userId,
      );
    }
  }

  PopupMenuButton<String> actionsMenu() {
    final colors = Theme.of(context).colorScheme;
    final foreground = colors.onSurface;
    final destructive = colors.error;

    PopupMenuEntry<String> item({
      required String value,
      required IconData icon,
      required String label,
      bool isDestructive = false,
    }) {
      final color = isDestructive ? destructive : foreground;
      return PopupMenuItem<String>(
        value: value,
        child: Row(
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 12),
            Text(label, style: TextStyle(color: color)),
          ],
        ),
      );
    }

    return PopupMenuButton<String>(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      icon: Icon(Icons.more_vert, color: foreground),
      onSelected: handleAction,
      itemBuilder: (_) => [
        item(
          value: 'profile',
          icon: Icons.person_outline,
          label: text('Профіль', 'Профиль', 'Profile'),
        ),
        item(
          value: 'remove',
          icon: Icons.person_remove_outlined,
          label: text(
            'Видалити користувача',
            'Удалить контакт',
            'Remove contact',
          ),
          isDestructive: true,
        ),
        item(
          value: 'block',
          icon: Icons.block_outlined,
          label: text('Заблокувати', 'Заблокировать', 'Block'),
          isDestructive: true,
        ),
        item(
          value: 'report',
          icon: Icons.flag_outlined,
          label: text('Поскаржитись', 'Пожаловаться', 'Report'),
          isDestructive: true,
        ),
      ],
    );
  }

  Widget actionButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: Material(
        color: dark ? const Color(0xff262626) : const Color(0xffeeeeF1),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onPressed,
          child: SizedBox(
            height: 74,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 27),
                const SizedBox(height: 4),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget buildAttachment(Map<String, dynamic> item, int tab) {
    final image = item['image']?.toString();
    final video = item['video']?.toString();
    final audio = item['audio']?.toString();
    final file = item['file']?.toString();
    final path = image ?? video ?? audio ?? file ?? '';
    final url = ApiConfig.fileUrl(path);

    if (tab == 0) {
      return GestureDetector(
        onTap: () {
          if (video != null) {
            Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute(
                builder: (_) => VideoViewScreen(
                  videoUrl: url,
                  onForward: () => forwardAttachment(item),
                  onShowInChat: () => Navigator.pop(context, chatTarget(item)),
                  onDelete: () async {
                    if (!await confirmDelete()) return false;
                    await chatService.deleteMessage(
                      int.tryParse('${item['id'] ?? 0}') ?? 0,
                    );
                    await load();
                    return true;
                  },
                ),
              ),
            );
          } else {
            openImageGallery(url);
          }
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (video != null)
                VideoMessagePreview(
                  videoUrl: url,
                  onTap: () => Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute(
                      builder: (_) => VideoViewScreen(
                        videoUrl: url,
                        onForward: () => forwardAttachment(item),
                        onShowInChat: () =>
                            Navigator.pop(context, chatTarget(item)),
                        onDelete: () async {
                          if (!await confirmDelete()) return false;
                          await chatService.deleteMessage(
                            int.tryParse('${item['id'] ?? 0}') ?? 0,
                          );
                          await load();
                          return true;
                        },
                      ),
                    ),
                  ),
                  maxWidth: 120,
                  maxHeight: 120,
                  fillAvailableSpace: true,
                )
              else
                CachedAppImage(imageUrl: url, fit: BoxFit.cover),
            ],
          ),
        ),
      );
    }

    if (tab == 2) {
      final track = musicTrack(item);
      return ListTile(
        leading: CircleAvatar(
          backgroundColor: const Color(0xff257bf5),
          foregroundColor: Colors.white,
          child: ListenableBuilder(
            listenable: AudioPlaybackService.instance,
            builder: (_, _) {
              final active =
                  AudioPlaybackService.instance.audioUrl == track.url;
              return Icon(
                active && AudioPlaybackService.instance.isPlaying
                    ? Icons.pause
                    : Icons.play_arrow,
              );
            },
          ),
        ),
        title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${track.duration ~/ 60}:${(track.duration % 60).toString().padLeft(2, '0')}',
        ),
        onTap: () => playMusic(item),
        trailing: attachmentOptionsButton(item, track.url),
      );
    }

    if (tab == 3) {
      final rawCreatedAt = item['created_at']?.toString();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 34),
              child: AudioMessagePlayer(
                audioUrl: url,
                duration: int.tryParse('${item['audio_duration'] ?? 0}') ?? 0,
                isMine: false,
                createdAt:
                    DateTime.tryParse(rawCreatedAt ?? '')?.toLocal() ??
                    DateTime.now(),
                status: 'read',
                messageId: int.tryParse('${item['id'] ?? 0}'),
                conversationId: widget.conversation.id,
              ),
            ),
            Positioned(
              top: 2,
              right: 0,
              child: attachmentOptionsButton(item, url),
            ),
          ],
        ),
      );
    }

    final title = item['file_name']?.toString().trim().isNotEmpty == true
        ? item['file_name'].toString()
        : tab == 2
        ? text('Музика', 'Музыка', 'Music')
        : text('Голосове повідомлення', 'Голосовое сообщение', 'Voice message');
    final icon = tab == 1
        ? Icons.insert_drive_file_outlined
        : tab == 2
        ? Icons.music_note_outlined
        : Icons.mic_none_outlined;
    return ListTile(
      leading: CircleAvatar(child: Icon(icon)),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        text(
          'Натисніть, щоб завантажити',
          'Нажмите, чтобы скачать',
          'Tap to download',
        ),
      ),
      onTap: path.isEmpty
          ? null
          : () => NativeFileActions.downloadUrl(url, name: title),
    );
  }

  @override
  Widget build(BuildContext context) {
    final avatar = isSaved || widget.conversation.avatar == null
        ? null
        : ApiConfig.fileUrl(widget.conversation.avatar);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final displayName = isSaved ? context.tr('saved_messages') : name;
    final tabs = [
      text('Медіа', 'Медиа', 'Media'),
      text('Файли', 'Файлы', 'Files'),
      text('Музика', 'Музыка', 'Music'),
      text('Голосові', 'Голосовые', 'Voice'),
    ];

    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        backgroundColor: dark
            ? const Color(0xff121212)
            : const Color(0xfff5f5f7),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          systemOverlayStyle: SystemUiService.styleForTheme(isDark: dark),
          elevation: 0,
          scrolledUnderElevation: 0,
          actions: isSaved ? null : [actionsMenu()],
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  CircleAvatar(
                    radius: 58,
                    backgroundColor: isSaved
                        ? const Color(0xff35a7e7)
                        : IdentityColors.avatarBackground(identity),
                    foregroundImage: cachedImageProvider(
                      avatar,
                      cacheSize: 384,
                    ),
                    child: isSaved
                        ? const Icon(
                            Icons.bookmark_border,
                            color: Colors.white,
                            size: 62,
                          )
                        : avatar == null
                        ? Text(
                            displayName.isEmpty
                                ? '?'
                                : displayName[0].toUpperCase(),
                            style: const TextStyle(
                              fontSize: 42,
                              color: Colors.white,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    displayName,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (!isSaved) ...[
                    const SizedBox(height: 4),
                    Text(
                      statusText(),
                      style: TextStyle(
                        color: widget.isOnline ? Colors.green : Colors.grey,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
                      child: Row(
                        children: [
                          actionButton(
                            icon: Icons.chat_bubble_outline,
                            label: text('Написати', 'Чат', 'Chat'),
                            onPressed: () => Navigator.pop(context),
                          ),
                          const SizedBox(width: 8),
                          actionButton(
                            icon: muted
                                ? Icons.notifications_off_outlined
                                : Icons.notifications_outlined,
                            label: muted
                                ? text('Увімкнути', 'Включить', 'Enable')
                                : text('Вимкнути', 'Отключить', 'Disable'),
                            onPressed: toggleMute,
                          ),
                          const SizedBox(width: 8),
                          actionButton(
                            icon: Icons.call_outlined,
                            label: text('Аудіо', 'Звонок', 'Call'),
                            onPressed: () => widget.onCall(false),
                          ),
                          const SizedBox(width: 8),
                          actionButton(
                            icon: Icons.videocam_outlined,
                            label: text('Відео', 'Видео', 'Video'),
                            onPressed: () => widget.onCall(true),
                          ),
                        ],
                      ),
                    ),
                  ] else
                    const SizedBox(height: 22),
                  Container(
                    color: dark ? const Color(0xff1d1d1f) : Colors.white,
                    child: TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      dividerColor: Colors.transparent,
                      indicatorColor: dark
                          ? Colors.white
                          : const Color(0xff257fb0),
                      labelColor: dark ? Colors.white : const Color(0xff257fb0),
                      unselectedLabelColor: Colors.grey,
                      tabs: tabs.map((label) => Tab(text: label)).toList(),
                    ),
                  ),
                  GlobalAudioMiniPlayer(
                    onShowInChat: (track) => Navigator.pop(context, {
                      'messageId': track.messageId,
                      'createdAtMs': track.createdAt
                          .toUtc()
                          .millisecondsSinceEpoch,
                    }),
                    onDeleted: (_) => load(),
                  ),
                  Expanded(
                    child: TabBarView(
                      children: List.generate(tabs.length, (tab) {
                        final items = attachmentsFor(tab);
                        if (items.isEmpty) {
                          return Center(
                            child: Text(
                              text(
                                'У чаті ще немає таких файлів',
                                'В чате ещё нет таких файлов',
                                'There are no such files in this chat yet',
                              ),
                            ),
                          );
                        }
                        if (tab == 0) {
                          return GridView.builder(
                            padding: const EdgeInsets.all(3),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  mainAxisSpacing: 3,
                                  crossAxisSpacing: 3,
                                ),
                            itemCount: items.length,
                            itemBuilder: (_, index) =>
                                buildAttachment(items[index], tab),
                          );
                        }
                        final list = ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (_, index) =>
                              buildAttachment(items[index], tab),
                        );
                        return list;
                      }),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
