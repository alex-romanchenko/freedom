import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/conversation_model.dart';
import '../models/group_member_event.dart';
import '../models/message_model.dart';
import '../services/bottom_nav_visibility_service.dart';
import '../services/chat_service.dart';
import '../services/full_screen_call_permission_service.dart';
import '../services/main_tab_navigation_service.dart';
import '../services/shared_content_service.dart';
import '../services/socket_service.dart';
import '../theme/app_theme_controller.dart';
import '../theme/app_colors.dart';
import '../utils/identity_colors.dart';
import '../utils/message_text_envelope.dart';
import '../widgets/cached_media.dart';
import '../widgets/compact_media_preview.dart';
import '../widgets/global_audio_mini_player.dart';
import 'call_screen.dart';
import 'chat_screen.dart';
import 'chat_background_screen.dart';
import 'create_group_screen.dart';
import 'new_message_screen.dart';

class ChatListScreen extends StatefulWidget {
  static final ValueNotifier<int> resetSearchSignal = ValueNotifier<int>(0);

  final VoidCallback? onUnreadChanged;
  final VoidCallback? onBack;

  const ChatListScreen({super.key, this.onUnreadChanged, this.onBack});

  static void resetSearch() {
    resetSearchSignal.value++;
  }

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen>
    with WidgetsBindingObserver {
  final socket = SocketService.instance;
  final TextEditingController searchController = TextEditingController();
  final FocusNode searchFocusNode = FocusNode();
  final ScrollController listScrollController = ScrollController();
  Timer? searchDebounce;

  List<ConversationModel> conversations = [];
  List<ChatSearchResult> searchResults = [];
  Set<String> onlineUsers = {};
  int? currentUserId;
  bool loading = true;
  bool searchingMessages = false;
  bool loadingMoreSearch = false;
  bool hasMoreSearch = false;
  Object? loadError;
  int activeTab = 0;
  Map<int, int> seenUnreadByConversation = {};
  String searchQuery = '';
  int searchOffset = 0;
  int searchGeneration = 0;
  static const int searchLimit = 20;

  List<ConversationModel> get privateConversations =>
      conversations.where((item) => !item.isGroup).toList();

  List<ConversationModel> get groupConversations =>
      conversations.where((item) => item.isGroup).toList();

  bool get isSearching => searchQuery.trim().isNotEmpty;

  List<ConversationModel> get visibleConversations =>
      activeTab == 0 ? privateConversations : groupConversations;

  int get privateUnreadCount => unreadCountFor(privateConversations);
  int get groupUnreadCount => unreadCountFor(groupConversations);

  int get privateNewUnreadCount => newUnreadCountFor(privateConversations);
  int get groupNewUnreadCount => newUnreadCountFor(groupConversations);

  int mentionUnreadCountFor(List<ConversationModel> items) =>
      items.fold<int>(0, (sum, item) => sum + item.mentionUnreadCount);

  int get privateMentionUnreadCount =>
      mentionUnreadCountFor(privateConversations);

  int get groupMentionUnreadCount => mentionUnreadCountFor(groupConversations);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    BottomNavVisibilityService.show();
    ChatListScreen.resetSearchSignal.addListener(handleResetSearch);
    loadSeenUnreadState();
    loadCurrentUserId();
    loadConversations(showLoading: true);
    listenPresence();
    listScrollController.addListener(handleListScroll);
    SharedContentService.instance.addListener(handleSharedContent);
    WidgetsBinding.instance.addPostFrameCallback((_) => handleSharedContent());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(loadConversations());
      widget.onUnreadChanged?.call();
    }
  }

  void handleSharedContent() {
    if (!mounted || !SharedContentService.instance.hasPendingContent) return;
    MainTabNavigationService.openChats();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Оберіть чат, щоб надіслати файл')),
    );
  }

  Future<void> loadSeenUnreadState() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('chatListSeenUnreadByConversation');
    if (raw == null || raw.isEmpty) return;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;

      final next = <int, int>{};
      decoded.forEach((key, value) {
        final conversationId = int.tryParse(key.toString());
        final unread = int.tryParse(value.toString());
        if (conversationId != null && unread != null && unread > 0) {
          next[conversationId] = unread;
        }
      });

      if (!mounted) return;
      setState(() {
        seenUnreadByConversation = next;
      });
    } catch (_) {}
  }

  Future<void> saveSeenUnreadState() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = seenUnreadByConversation.map(
      (key, value) => MapEntry(key.toString(), value),
    );
    await prefs.setString(
      'chatListSeenUnreadByConversation',
      jsonEncode(encoded),
    );
  }

  int unreadCountFor(List<ConversationModel> items) {
    return items.fold<int>(0, (sum, item) => sum + item.unreadCount);
  }

  int newUnreadCountFor(List<ConversationModel> items) {
    return items.fold<int>(0, (sum, item) {
      final seenUnread = seenUnreadByConversation[item.id] ?? 0;
      final delta = item.unreadCount - seenUnread;
      return sum + (delta > 0 ? delta : 0);
    });
  }

  String cappedBadgeText(int count) => count > 99 ? '99+' : count.toString();

  void markTabUnreadSeen(int tab) {
    final items = tab == 0 ? privateConversations : groupConversations;
    var changed = false;

    for (final item in items) {
      if (item.unreadCount > 0) {
        if (seenUnreadByConversation[item.id] != item.unreadCount) {
          seenUnreadByConversation[item.id] = item.unreadCount;
          changed = true;
        }
      } else if (seenUnreadByConversation.remove(item.id) != null) {
        changed = true;
      }
    }

    if (changed) {
      unawaited(saveSeenUnreadState());
    }
  }

  void syncSeenUnreadAfterConversationsChanged() {
    final conversationIds = conversations.map((item) => item.id).toSet();
    var changed = false;

    seenUnreadByConversation.removeWhere((id, _) {
      final remove = !conversationIds.contains(id);
      if (remove) changed = true;
      return remove;
    });

    for (final item in conversations) {
      final seenUnread = seenUnreadByConversation[item.id];
      if (item.unreadCount <= 0 && seenUnread != null) {
        seenUnreadByConversation.remove(item.id);
        changed = true;
      } else if (seenUnread != null && seenUnread > item.unreadCount) {
        seenUnreadByConversation[item.id] = item.unreadCount;
        changed = true;
      }
    }

    if (changed) {
      unawaited(saveSeenUnreadState());
    }
  }

  Future<void> loadCurrentUserId() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      currentUserId = int.tryParse(prefs.getString('userId') ?? '');
    });
  }

  void listenPresence() {
    socket.connect().then((_) {
      socket.emit('getOnlineUsers', {});
    });

    socket.listen('onlineUsers', handleOnlineUsers);
    socket.listen('userOnline', handleUserOnline);
    socket.listen('userOffline', handleUserOffline);
    socket.listen('groupAdded', handleGroupChanged);
    socket.listen('groupRemoved', handleGroupChanged);
    socket.listen('newMessage', handleConversationChanged);
    socket.listen('messageRequestResolved', handleConversationChanged);
    socket.listen('messagesRead', handleConversationChanged);
    socket.listen('messagesDelivered', handleConversationChanged);
    socket.listen('reactionNotification', handleConversationChanged);
    socket.listen('conversationCleared', handleConversationChanged);
    socket.listen('conversationDeleted', handleConversationChanged);
  }

  void handleOnlineUsers(dynamic data) {
    if (!mounted || data is! Map) return;

    final users = data['users'];
    if (users is! List) return;

    setState(() {
      onlineUsers = users.map((id) => id.toString()).toSet();
    });
  }

  void handleUserOnline(dynamic data) {
    if (!mounted || data is! Map) return;

    final userId = data['userId']?.toString();
    if (userId == null) return;

    setState(() {
      onlineUsers.add(userId);
    });
  }

  void handleUserOffline(dynamic data) {
    if (!mounted || data is! Map) return;

    final userId = data['userId']?.toString();
    if (userId == null) return;

    setState(() {
      onlineUsers.remove(userId);
    });
  }

  void handleGroupChanged(dynamic data) {
    if (!mounted) return;
    loadConversations();
  }

  void handleConversationChanged(dynamic data) {
    if (!mounted) return;
    loadConversations();
    widget.onUnreadChanged?.call();
  }

  Future<void> loadConversations({bool showLoading = false}) async {
    if (showLoading) {
      setState(() {
        loading = true;
        loadError = null;
      });
    }

    try {
      final items = await ChatService().getConversations();
      if (!mounted) return;

      setState(() {
        conversations = items;
        loading = false;
        loadError = null;
      });
      syncSeenUnreadAfterConversationsChanged();
      if (activeTab == 0 || activeTab == 1) {
        markTabUnreadSeen(activeTab);
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        loadError = e;
      });
    }
  }

  Future<void> refresh() async {
    clearSearch();
    await loadConversations(showLoading: conversations.isEmpty);
  }

  void handleResetSearch() {
    clearSearch();
  }

  void clearSearch() {
    searchDebounce?.cancel();
    searchGeneration++;
    searchController.clear();
    searchFocusNode.unfocus();

    if (!mounted) return;
    setState(() {
      searchQuery = '';
      searchResults = [];
      searchingMessages = false;
      loadingMoreSearch = false;
      hasMoreSearch = false;
      searchOffset = 0;
      loadError = null;
    });
  }

  void handleListScroll() {
    if (!isSearching ||
        loadingMoreSearch ||
        searchingMessages ||
        !hasMoreSearch ||
        !listScrollController.hasClients) {
      return;
    }

    final position = listScrollController.position;
    if (position.pixels >= position.maxScrollExtent - 420) {
      searchMessages(loadMore: true);
    }
  }

  void onSearchChanged(String value) {
    setState(() => searchQuery = value);
    searchDebounce?.cancel();

    final query = value.trim();
    if (query.length < 2) {
      searchGeneration++;
      setState(() {
        searchResults = [];
        searchingMessages = false;
        loadingMoreSearch = false;
        hasMoreSearch = false;
        searchOffset = 0;
      });
      return;
    }

    searchDebounce = Timer(const Duration(milliseconds: 320), () {
      searchMessages(reset: true);
    });
  }

  Future<void> searchMessages({
    bool reset = false,
    bool loadMore = false,
  }) async {
    final query = searchQuery.trim();
    if (query.length < 2) return;
    if (searchingMessages || loadingMoreSearch) return;

    final offset = reset ? 0 : searchOffset;
    final generation = ++searchGeneration;
    setState(() {
      if (loadMore) {
        loadingMoreSearch = true;
      } else {
        searchingMessages = true;
        if (reset) {
          searchResults = [];
          searchOffset = 0;
          hasMoreSearch = false;
        }
      }
    });

    try {
      final results = await ChatService().searchMessages(
        query: query,
        limit: searchLimit,
        offset: offset,
      );
      if (!mounted ||
          query != searchQuery.trim() ||
          generation != searchGeneration) {
        return;
      }

      setState(() {
        searchResults = reset ? results : [...searchResults, ...results];
        searchOffset = offset + results.length;
        hasMoreSearch = results.length == searchLimit;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => loadError = error);
    } finally {
      if (mounted) {
        setState(() {
          searchingMessages = false;
          loadingMoreSearch = false;
        });
      }
    }
  }

  void temporarilyDisableSearchFocus() {
    FocusManager.instance.primaryFocus?.unfocus();
    searchFocusNode.unfocus();
    searchFocusNode.canRequestFocus = false;
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      if (mounted) searchFocusNode.canRequestFocus = true;
    });
  }

  Future<bool> confirmChatAction({
    required String title,
    required String message,
    required String confirmText,
    bool destructive = false,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Theme.of(dialogContext).colorScheme.surface,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.tr('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: destructive
                  ? (isDark ? const Color(0xff2a1719) : const Color(0xfffff1f2))
                  : Theme.of(dialogContext).colorScheme.primary,
              foregroundColor: destructive
                  ? Colors.red
                  : Theme.of(dialogContext).colorScheme.onPrimary,
              elevation: 0,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmText),
          ),
        ],
      ),
    );

    return result == true;
  }

  Future<void> showChatOptions(ConversationModel conversation) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: Text(context.tr('clear_chat')),
                onTap: () => Navigator.of(sheetContext).pop('clear'),
              ),
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: 0.5),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: Text(
                  context.tr('delete_chat'),
                  style: const TextStyle(color: Colors.red),
                ),
                onTap: () => Navigator.of(sheetContext).pop('delete'),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || action == null) return;

    if (action == 'clear') {
      final confirmed = await confirmChatAction(
        title: context.tr('clear_chat'),
        message: context.tr('clear_chat_confirm'),
        confirmText: context.tr('clear'),
      );
      if (!confirmed || !mounted) return;

      await runChatAction(
        () => ChatService().clearConversation(conversation.id),
      );
      return;
    }

    if (action == 'delete') {
      final confirmed = await confirmChatAction(
        title: context.tr('delete_chat'),
        message: context.tr('delete_chat_confirm'),
        confirmText: context.tr('delete'),
        destructive: true,
      );
      if (!confirmed || !mounted) return;

      await runChatAction(() => ChatService().deleteConversation(conversation));
    }
  }

  Future<void> runChatAction(Future<void> Function() action) async {
    try {
      await action();
      if (!mounted) return;
      await refresh();
      widget.onUnreadChanged?.call();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  String formatChatTime(DateTime? value) {
    if (value == null) return '';

    final local = value.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final messageDay = DateTime(local.year, local.month, local.day);
    final dayDiff = today.difference(messageDay).inDays;
    final sameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;

    if (sameDay) {
      return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    }

    if (dayDiff > 0 && dayDiff < 7) {
      return localizedWeekday(local.weekday);
    }

    if (local.year == now.year) {
      return '${local.day} ${localizedMonth(local.month)}';
    }

    return '${local.day.toString().padLeft(2, '0')}.${local.month.toString().padLeft(2, '0')}.${local.year}';
  }

  String localizedWeekday(int weekday) {
    final language = AppLanguageScope.of(context).code;
    const values = {
      'en': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
      'uk': ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'нд'],
      'ru': ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'],
    };

    return values[language]?[weekday - 1] ?? values['en']![weekday - 1];
  }

  String localizedMonth(int month) {
    final language = AppLanguageScope.of(context).code;
    const values = {
      'en': [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ],
      'uk': [
        'Січ',
        'Лют',
        'Бер',
        'Квіт',
        'Трав',
        'Черв',
        'Лип',
        'Серп',
        'Вер',
        'Жовт',
        'Лист',
        'Груд',
      ],
      'ru': [
        'Янв',
        'Фев',
        'Мар',
        'Апр',
        'Май',
        'Июн',
        'Июл',
        'Авг',
        'Сен',
        'Окт',
        'Ноя',
        'Дек',
      ],
    };

    return values[language]?[month - 1] ?? values['en']![month - 1];
  }

  String lastMessagePreview(ConversationModel conversation) {
    final reactionPreview = conversation.reactionPreview;
    if (reactionPreview != null) {
      final actor = reactionPreview['actor_name']?.toString().trim();
      final reaction = reactionPreview['reaction']?.toString().trim();
      if (actor != null &&
          actor.isNotEmpty &&
          reaction != null &&
          reaction.isNotEmpty) {
        return switch (AppLanguage.instance.code) {
          'uk' => '$actor відреагував(ла) $reaction на ваше повідомлення',
          'ru' => '$actor поставил(а) $reaction на ваше сообщение',
          _ => '$actor reacted $reaction to your message',
        };
      }
    }
    if (conversation.messageRequest) return context.tr('message_request');
    final rawText = conversation.lastMessageText?.trim() ?? '';
    final text = visibleMessageBody(rawText);
    final memberEvent = GroupMemberAddedEvent.tryParse(text);
    if (memberEvent != null) {
      return '${context.tr('group_member_added_before')} ${memberEvent.name} ${context.tr('group_member_added_after')}';
    }
    final callEvent = CallEventInfo.tryParse(text);
    if (callEvent != null) return callEventTitle(callEvent);
    if (isGifPreview(conversation)) return 'GIF';
    if (text.isNotEmpty) return text;
    if (conversation.lastMessageImage != null) return context.tr('photo');
    if (conversation.lastMessageVideo != null) return context.tr('video');
    if (conversation.lastMessageAudio != null) return context.tr('audio');
    if (conversation.lastMessageFile != null) {
      if ((conversation.lastMessageFileMime ?? '').startsWith('audio/')) {
        return conversation.lastMessageFileName ?? context.tr('music');
      }
      return conversation.lastMessageFileName ?? context.tr('file');
    }
    return '';
  }

  bool isForwardedPreview(ConversationModel conversation) =>
      (conversation.lastMessageText?.trim().startsWith('FORWARDED|') ?? false);

  bool isGifPreview(ConversationModel conversation) {
    final image = conversation.lastMessageImage;
    if (image == null || image.isEmpty) return false;
    return image.split('?').first.toLowerCase().endsWith('.gif');
  }

  List<ConversationMediaPreview> conversationMediaPreviews(
    ConversationModel conversation,
  ) {
    final provided = conversation.lastMessageMediaPreviews;
    if (provided.isNotEmpty) {
      if (provided.last.type == 'video') return [provided.last];
      return provided.length <= 3
          ? provided
          : provided.sublist(provided.length - 3);
    }

    final video = conversation.lastMessageVideo;
    if (video != null && video.isNotEmpty) {
      return [ConversationMediaPreview(type: 'video', path: video)];
    }
    final image = conversation.lastMessageImage;
    if (image != null && image.isNotEmpty) {
      return [
        ConversationMediaPreview(
          type: isGifPreview(conversation) ? 'gif' : 'image',
          path: image,
        ),
      ];
    }
    return const [];
  }

  Widget buildConversationMediaPreviews(
    List<ConversationMediaPreview> previews,
  ) {
    const size = 28.0;
    const step = 21.0;
    final width = size + (previews.length - 1) * step;

    return SizedBox(
      width: width,
      height: size,
      child: Stack(
        children: [
          for (var index = 0; index < previews.length; index++)
            Positioned(
              left: index * step,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.surface,
                    width: 1,
                  ),
                ),
                child: CompactMediaPreview(
                  key: ValueKey(
                    'chat-media-${previews[index].type}-${previews[index].path}',
                  ),
                  type: previews[index].type,
                  mediaUrl: ApiConfig.fileUrl(previews[index].path),
                  width: size - 2,
                  height: size - 2,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool isMediaPreview(ConversationModel conversation) {
    if (conversation.reactionPreview != null) return false;
    if (isGifPreview(conversation)) return true;
    final text = conversation.lastMessageText?.trim() ?? '';
    if (GroupMemberAddedEvent.tryParse(text) != null) return false;
    if (CallEventInfo.tryParse(text) != null) return true;
    return text.isEmpty &&
        (conversation.lastMessageImage != null ||
            conversation.lastMessageVideo != null ||
            conversation.lastMessageAudio != null ||
            conversation.lastMessageFile != null);
  }

  IconData mediaPreviewIcon(ConversationModel conversation) {
    final text = conversation.lastMessageText?.trim() ?? '';
    final callEvent = CallEventInfo.tryParse(text);
    if (callEvent != null) {
      return callEvent.isVideo ? Icons.videocam_outlined : Icons.call_outlined;
    }
    if (conversation.lastMessageImage != null) return Icons.image_outlined;
    if (conversation.lastMessageVideo != null) return Icons.play_circle_outline;
    if (conversation.lastMessageAudio != null) {
      return Icons.keyboard_voice_outlined;
    }
    if ((conversation.lastMessageFileMime ?? '').startsWith('audio/')) {
      return Icons.music_note_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  String callEventTitle(CallEventInfo event) {
    if (event.status == 'missed' ||
        event.status == 'rejected' ||
        event.status == 'canceled') {
      return event.isOutgoingFor(currentUserId)
          ? context.tr('canceled_call')
          : context.tr('missed_call');
    }
    if (event.isIncomingFor(currentUserId)) {
      final duration = callDurationText(event.durationSeconds);
      return duration.isEmpty
          ? context.tr('incoming_call')
          : '${context.tr('incoming_call')} ($duration)';
    }

    final duration = callDurationText(event.durationSeconds);
    return duration.isEmpty
        ? context.tr('outgoing_call')
        : '${context.tr('outgoing_call')} ($duration)';
  }

  String callDurationText(int seconds) {
    if (seconds <= 0) return '';
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final restSeconds = seconds % 60;

    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${restSeconds.toString().padLeft(2, '0')}';
    }

    return '$minutes:${restSeconds.toString().padLeft(2, '0')}';
  }

  Widget buildMessageStatus(ConversationModel conversation) {
    if (conversation.isSaved) return const SizedBox.shrink();
    final isMine =
        currentUserId != null &&
        conversation.lastMessageSenderId != null &&
        conversation.lastMessageSenderId == currentUserId;

    if (!isMine) return const SizedBox.shrink();

    final status = conversation.lastMessageStatus ?? 'sent';
    final isRead = status == 'read';
    final isDelivered = status == 'delivered' || isRead;
    final color = isRead ? const Color(0xff35a7e7) : Colors.grey;

    return Padding(
      padding: const EdgeInsets.only(right: 3),
      child: Icon(
        isDelivered ? Icons.done_all : Icons.done,
        size: 18,
        color: color,
      ),
    );
  }

  Widget buildUnreadBadge(ConversationModel conversation) {
    if (conversation.unreadCount <= 0 && conversation.mentionUnreadCount <= 0) {
      return const SizedBox.shrink();
    }

    Widget badge(String text, Color color) => Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      constraints: const BoxConstraints(minWidth: 22),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    Widget mentionBadge() => const Padding(
      padding: EdgeInsets.only(left: 6),
      child: Text(
        '@',
        style: TextStyle(
          color: AppColors.online,
          fontSize: 21,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (conversation.mentionUnreadCount > 0) mentionBadge(),
        if (conversation.unreadCount > 0)
          badge('${conversation.unreadCount}', AppColors.online),
      ],
    );
  }

  Widget tabButton({
    required String label,
    required bool active,
    required int unreadCount,
    required int mentionUnreadCount,
    required int newUnreadCount,
    required VoidCallback onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    final showBadge = unreadCount > 0 || mentionUnreadCount > 0;
    final badgeColor = newUnreadCount > 0
        ? AppColors.online
        : colors.onSurface.withValues(alpha: 0.42);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                      color: active
                          ? colors.onSurface
                          : colors.onSurface.withValues(alpha: 0.58),
                    ),
                  ),
                  if (showBadge) ...[
                    const SizedBox(width: 7),
                    if (mentionUnreadCount > 0)
                      const Padding(
                        padding: EdgeInsets.only(right: 5),
                        child: Text(
                          '@',
                          style: TextStyle(
                            color: AppColors.online,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            height: 1,
                          ),
                        ),
                      ),
                    if (unreadCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        constraints: const BoxConstraints(minWidth: 20),
                        decoration: BoxDecoration(
                          color: badgeColor,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          cappedBadgeText(unreadCount),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
              if (active)
                Positioned(
                  bottom: 0,
                  child: Container(
                    width: 46,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget tabs() {
    return Row(
      children: [
        tabButton(
          label: context.tr('chats'),
          active: activeTab == 0,
          unreadCount: privateUnreadCount,
          mentionUnreadCount: privateMentionUnreadCount,
          newUnreadCount: privateNewUnreadCount,
          onTap: () {
            if (activeTab == 0) return;
            setState(() {
              activeTab = 0;
              markTabUnreadSeen(0);
            });
          },
        ),
        tabButton(
          label: context.tr('groups'),
          active: activeTab == 1,
          unreadCount: groupUnreadCount,
          mentionUnreadCount: groupMentionUnreadCount,
          newUnreadCount: groupNewUnreadCount,
          onTap: () {
            if (activeTab == 1) return;
            setState(() {
              activeTab = 1;
              markTabUnreadSeen(1);
            });
          },
        ),
      ],
    );
  }

  Future<void> openAudioCall(ConversationModel conversation) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final canStart = await FullScreenCallPermissionService.prepareOutgoingCall(
      context,
    );
    if (!canStart || !navigator.mounted) return;

    navigator.push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CallScreen(conversation: conversation, isVideo: false),
      ),
    );
  }

  Future<void> openCreateGroup() async {
    temporarilyDisableSearchFocus();
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const CreateGroupScreen()),
    );

    if (created == true) {
      refresh();
    }
  }

  Future<void> openNewMessage() async {
    temporarilyDisableSearchFocus();
    final changed = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const NewMessageScreen()));
    if (changed == true) refresh();
  }

  Widget searchField() {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      child: TextField(
        controller: searchController,
        focusNode: searchFocusNode,
        onChanged: onSearchChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: context.tr('search_chats'),
          filled: true,
          fillColor: isDark ? const Color(0xff171717) : const Color(0xfff1f3f5),
          prefixIcon: Icon(
            Icons.search,
            color: colors.onSurface.withValues(alpha: 0.58),
          ),
          suffixIcon: searchQuery.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    searchController.clear();
                    setState(() => searchQuery = '');
                  },
                ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(22),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 13,
          ),
        ),
      ),
    );
  }

  Widget appMenu() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    return PopupMenuButton<String>(
      tooltip: 'Menu',
      icon: const Icon(Icons.more_vert),
      color: isDark
          ? Color.alphaBlend(
              Colors.white.withValues(alpha: .07),
              colors.surface,
            )
          : colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: isDark ? 14 : 8,
      shadowColor: isDark ? Colors.black.withValues(alpha: .68) : null,
      shape: isDark
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                color: colors.onSurface.withValues(alpha: .11),
                width: .65,
              ),
            )
          : null,
      onSelected: (value) {
        if (value == 'theme') {
          temporarilyDisableSearchFocus();
          AppThemeController.instance.toggle();
        } else if (value == 'new_group') {
          openCreateGroup();
        } else if (value == 'chat_background') {
          temporarilyDisableSearchFocus();
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ChatBackgroundScreen()),
          );
        } else if (value == 'saved_messages') {
          unawaited(openSavedMessages());
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'theme',
          child: Row(
            children: [
              Icon(
                isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              ),
              const SizedBox(width: 14),
              Text(context.tr(isDark ? 'day_mode' : 'night_mode')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'chat_background',
          child: Row(
            children: [
              const Icon(Icons.wallpaper_outlined),
              const SizedBox(width: 14),
              Text(chatBackgroundMenuLabel()),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'new_group',
          child: Row(
            children: [
              const Icon(Icons.group_add_outlined),
              const SizedBox(width: 14),
              Text(context.tr('new_group')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'saved_messages',
          child: Row(
            children: [
              const Icon(Icons.bookmark_border),
              const SizedBox(width: 14),
              Text(context.tr('saved_messages')),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> openSavedMessages() async {
    temporarilyDisableSearchFocus();
    try {
      final existing = conversations.where((item) => item.isSaved).firstOrNull;
      final conversation =
          existing ?? await ChatService().createSavedConversation();
      if (!mounted) return;

      await Navigator.push<bool>(
        context,
        ChatScreen.route(
          conversation: conversation,
          initialSharedContent: SharedContentService.instance.take(),
          onMessagesRead: () {
            refresh();
            widget.onUnreadChanged?.call();
          },
        ),
      );

      if (!mounted) return;
      temporarilyDisableSearchFocus();
      BottomNavVisibilityService.show();
      await refresh();
      widget.onUnreadChanged?.call();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  String chatBackgroundMenuLabel() {
    return switch (AppLanguageScope.of(context).code) {
      'uk' => '\u0424\u043e\u043d \u0447\u0430\u0442\u0443',
      'ru' => '\u0424\u043e\u043d \u0447\u0430\u0442\u0430',
      _ => 'Chat background',
    };
  }

  String searchSnippet(String text, String query) {
    final trimmed = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (trimmed.length <= 96) return trimmed;

    final lower = trimmed.toLowerCase();
    final matchIndex = lower.indexOf(query.toLowerCase());
    if (matchIndex < 0) return '${trimmed.substring(0, 96)}...';

    final start = (matchIndex - 28).clamp(0, trimmed.length);
    final end = (matchIndex + query.length + 64).clamp(0, trimmed.length);
    return '${start > 0 ? '...' : ''}${trimmed.substring(start, end)}${end < trimmed.length ? '...' : ''}';
  }

  TextSpan highlightedTextSpan({
    required String text,
    required String query,
    required TextStyle normalStyle,
    required TextStyle highlightStyle,
  }) {
    if (query.isEmpty) return TextSpan(text: text, style: normalStyle);

    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;

    while (true) {
      final index = lowerText.indexOf(lowerQuery, start);
      if (index < 0) break;
      if (index > start) {
        spans.add(
          TextSpan(text: text.substring(start, index), style: normalStyle),
        );
      }
      spans.add(
        TextSpan(
          text: text.substring(index, index + query.length),
          style: highlightStyle,
        ),
      );
      start = index + query.length;
    }

    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start), style: normalStyle));
    }

    return TextSpan(children: spans);
  }

  Widget buildSearchResultTile(ChatSearchResult result) {
    final colors = Theme.of(context).colorScheme;
    final query = searchQuery.trim();
    final snippet = searchSnippet(result.text, query);
    final title = result.isSaved
        ? context.tr('saved_messages')
        : result.displayName ?? result.username ?? 'Unknown';
    final identityKey = result.username ?? title;
    final isOnline =
        !result.isGroup &&
        !result.isSaved &&
        result.userId != null &&
        onlineUsers.contains(result.userId.toString());

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () async {
          temporarilyDisableSearchFocus();
          clearSearch();
          await Navigator.push<bool>(
            context,
            ChatScreen.route(
              conversation: result.conversation,
              initialMessageId: result.messageId,
              initialMessageCreatedAt: result.createdAt,
              initialSharedContent: SharedContentService.instance.take(),
              onMessagesRead: () {
                refresh();
                widget.onUnreadChanged?.call();
              },
            ),
          );

          temporarilyDisableSearchFocus();
          BottomNavVisibilityService.show();
          refresh();
          widget.onUnreadChanged?.call();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  CircleAvatar(
                    radius: 29,
                    backgroundColor: result.isSaved
                        ? const Color(0xff35a7e7)
                        : IdentityColors.avatarBackground(identityKey),
                    foregroundColor: IdentityColors.avatarForeground,
                    backgroundImage: cachedImageProvider(
                      result.isSaved ? '' : ApiConfig.fileUrl(result.avatar),
                    ),
                    child: result.isSaved
                        ? const Icon(
                            Icons.bookmark_border,
                            color: Colors.white,
                            size: 34,
                          )
                        : ApiConfig.fileUrl(result.avatar).isEmpty
                        ? Text(
                            (title.isEmpty ? '?' : title[0]).toUpperCase(),
                            style: const TextStyle(
                              color: IdentityColors.avatarForeground,
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        : null,
                  ),
                  if (isOnline)
                    Positioned(
                      right: 0,
                      bottom: 2,
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          color: AppColors.online,
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.surface, width: 2),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Text(
                          formatChatTime(result.createdAt),
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    RichText(
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      text: highlightedTextSpan(
                        text: snippet,
                        query: query,
                        normalStyle: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                        highlightStyle: const TextStyle(
                          color: Color(0xff2f80ed),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildCallSwipeBackground() {
    return Container(
      color: const Color(0xff18b66f),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.call, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 14),
          Text(
            context.tr('call'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget buildConversationTile(ConversationModel conversation) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isOnline =
        !conversation.isGroup &&
        !conversation.isSaved &&
        conversation.userId != null &&
        onlineUsers.contains(conversation.userId.toString());
    final preview = lastMessagePreview(conversation);
    final mediaPreview = isMediaPreview(conversation);
    final mediaPreviews = conversationMediaPreviews(conversation);
    final forwardedPreview = isForwardedPreview(conversation);
    final timeText = formatChatTime(conversation.lastMessageCreatedAt);
    final title = conversation.isSaved
        ? context.tr('saved_messages')
        : conversation.displayName ?? conversation.username ?? 'Unknown';
    final identityKey = conversation.username ?? title;
    final avatarUrl = conversation.isSaved
        ? ''
        : ApiConfig.fileUrl(conversation.avatar);
    final avatarName = title;

    final tile = Material(
      color: isDark ? colors.surface : Colors.transparent,
      shape: isDark
          ? RoundedRectangleBorder(
              side: BorderSide(
                color: colors.onSurface.withValues(alpha: .11),
                width: .65,
              ),
            )
          : null,
      child: InkWell(
        onTap: () async {
          temporarilyDisableSearchFocus();
          await Navigator.push<bool>(
            context,
            ChatScreen.route(
              conversation: conversation,
              initialSharedContent: SharedContentService.instance.take(),
              onMessagesRead: () {
                refresh();
                widget.onUnreadChanged?.call();
              },
            ),
          );

          temporarilyDisableSearchFocus();
          BottomNavVisibilityService.show();
          refresh();
          widget.onUnreadChanged?.call();
        },
        onLongPress: () => showChatOptions(conversation),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  CircleAvatar(
                    radius: 29,
                    backgroundColor: conversation.isSaved
                        ? const Color(0xff35a7e7)
                        : IdentityColors.avatarBackground(identityKey),
                    foregroundColor: IdentityColors.avatarForeground,
                    backgroundImage: cachedImageProvider(avatarUrl),
                    child: conversation.isSaved
                        ? const Icon(
                            Icons.bookmark_border,
                            color: Colors.white,
                            size: 34,
                          )
                        : avatarUrl.isEmpty
                        ? Text(
                            avatarName.isEmpty
                                ? '?'
                                : avatarName[0].toUpperCase(),
                            style: const TextStyle(
                              color: IdentityColors.avatarForeground,
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        : null,
                  ),
                  if (isOnline)
                    Positioned(
                      right: 0,
                      bottom: 2,
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          color: AppColors.online,
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.surface, width: 2),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                        buildMessageStatus(conversation),
                        Text(
                          timeText,
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              if (mediaPreviews.isNotEmpty) ...[
                                buildConversationMediaPreviews(mediaPreviews),
                                const SizedBox(width: 6),
                              ] else if (mediaPreview) ...[
                                Icon(
                                  mediaPreviewIcon(conversation),
                                  size: 17,
                                  color: const Color(0xff2f80ed),
                                ),
                                const SizedBox(width: 4),
                              ],
                              if (forwardedPreview) ...[
                                Icon(
                                  Icons.forward_outlined,
                                  size: 17,
                                  color: colors.onSurfaceVariant,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Expanded(
                                child: Text(
                                  preview,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: mediaPreview
                                        ? const Color(0xff2f80ed)
                                        : colors.onSurfaceVariant,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        buildUnreadBadge(conversation),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (conversation.isGroup || conversation.isSaved) return tile;

    return Dismissible(
      key: ValueKey('call-swipe-${conversation.id}-${conversation.userId}'),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: 0.88},
      movementDuration: const Duration(milliseconds: 220),
      resizeDuration: null,
      background: buildCallSwipeBackground(),
      confirmDismiss: (_) async {
        openAudioCall(conversation);
        return false;
      },
      child: tile,
    );
  }

  @override
  void dispose() {
    searchDebounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    ChatListScreen.resetSearchSignal.removeListener(handleResetSearch);
    SharedContentService.instance.removeListener(handleSharedContent);
    searchController.dispose();
    searchFocusNode.dispose();
    listScrollController.dispose();
    socket.unlisten('onlineUsers', handleOnlineUsers);
    socket.unlisten('userOnline', handleUserOnline);
    socket.unlisten('userOffline', handleUserOffline);
    socket.unlisten('groupAdded', handleGroupChanged);
    socket.unlisten('groupRemoved', handleGroupChanged);
    socket.unlisten('newMessage', handleConversationChanged);
    socket.unlisten('messageRequestResolved', handleConversationChanged);
    socket.unlisten('messagesRead', handleConversationChanged);
    socket.unlisten('messagesDelivered', handleConversationChanged);
    socket.unlisten('reactionNotification', handleConversationChanged);
    socket.unlisten('conversationCleared', handleConversationChanged);
    socket.unlisten('conversationDeleted', handleConversationChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onBack?.call();
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,

        floatingActionButton: Padding(
          // The root Scaffold draws Freedom's bottom navigation over this
          // nested navigator (extendBody: true), so reserve both that bar and
          // Android's system navigation inset here.
          padding: EdgeInsets.only(
            bottom: 104 + MediaQuery.viewPaddingOf(context).bottom,
          ),
          child: FloatingActionButton(
            tooltip: context.tr('new_message'),
            onPressed: openNewMessage,
            backgroundColor: const Color(0xff2f80ed),
            foregroundColor: Colors.white,
            shape: const CircleBorder(),
            child: const SizedBox(
              width: 32,
              height: 32,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(
                    Icons.chat_bubble_rounded,
                    size: 32,
                    color: Colors.white,
                  ),
                  Positioned(
                    top: 4,
                    child: Icon(
                      Icons.more_horiz_rounded,
                      size: 20,
                      color: Color(0xff2f80ed),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: widget.onBack,
          ),
          title: tabs(),
          centerTitle: true,
          backgroundColor: Theme.of(context).colorScheme.surface,
          actions: [appMenu()],
        ),

        body: Column(
          children: [
            const GlobalAudioMiniPlayer(),
            Expanded(
              child: Builder(
                builder: (context) {
                  if (loading && conversations.isEmpty) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (loadError != null && conversations.isEmpty) {
                    return Center(child: Text(loadError.toString()));
                  }

                  final items = visibleConversations;
                  final showEmptySearch =
                      isSearching &&
                      !searchingMessages &&
                      searchResults.isEmpty;

                  if (isSearching) {
                    return RefreshIndicator(
                      onRefresh: refresh,
                      child: ListView.builder(
                        controller: listScrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: searchingMessages || showEmptySearch
                            ? 2
                            : searchResults.length +
                                  1 +
                                  (loadingMoreSearch ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == 0) return searchField();

                          if (searchingMessages) {
                            return const Padding(
                              padding: EdgeInsets.only(top: 80),
                              child: Center(child: CircularProgressIndicator()),
                            );
                          }

                          if (showEmptySearch) {
                            return SizedBox(
                              height: MediaQuery.sizeOf(context).height * 0.45,
                              child: Center(
                                child: Text(context.tr('no_chat_results')),
                              ),
                            );
                          }

                          final resultIndex = index - 1;
                          if (resultIndex >= searchResults.length) {
                            return const Padding(
                              padding: EdgeInsets.symmetric(vertical: 18),
                              child: Center(child: CircularProgressIndicator()),
                            );
                          }

                          return buildSearchResultTile(
                            searchResults[resultIndex],
                          );
                        },
                      ),
                    );
                  }

                  if (items.isEmpty) {
                    return RefreshIndicator(
                      onRefresh: refresh,
                      child: ListView(
                        controller: listScrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          searchField(),
                          SizedBox(
                            height: MediaQuery.sizeOf(context).height * 0.5,
                            child: Center(
                              child: Text(context.tr('no_conversations')),
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return RefreshIndicator(
                    onRefresh: refresh,
                    child: ListView.separated(
                      controller: listScrollController,
                      itemCount: items.length + 1,
                      separatorBuilder: (_, index) => index == 0
                          ? const SizedBox.shrink()
                          : const SizedBox(height: 4),
                      itemBuilder: (context, index) {
                        if (index == 0) return searchField();
                        final c = items[index - 1];
                        return buildConversationTile(c);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
