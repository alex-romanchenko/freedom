import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../config/api_config.dart';
import '../localization/app_localizations.dart';
import '../models/conversation_model.dart';
import '../models/group_member_event.dart';
import '../models/group_info_model.dart';
import '../models/message_model.dart';
import '../services/bottom_nav_visibility_service.dart';
import '../services/audio_playback_service.dart';
import '../services/chat_service.dart';
import '../services/full_screen_call_permission_service.dart';
import '../services/group_service.dart';
import '../services/giphy_service.dart';
import '../services/native_file_actions.dart';
import '../services/push_service.dart';
import '../services/profile_service.dart';
import '../services/safety_service.dart';
import '../services/shared_content_service.dart';
import '../services/socket_service.dart';
import '../theme/app_colors.dart';
import '../theme/chat_background_controller.dart';
import '../utils/identity_colors.dart';
import '../utils/message_text_envelope.dart';
import '../widgets/attachment_picker_sheet.dart';
import '../widgets/audio_message_player.dart';
import '../widgets/cached_media.dart';
import '../widgets/compact_media_preview.dart';
import '../widgets/file_picker_sheet.dart';
import '../widgets/gallery_picker_sheet.dart';
import '../widgets/global_audio_mini_player.dart';
import '../widgets/local_audio_preview.dart';
import '../widgets/music_picker_sheet.dart' hide MusicTrack;
import '../widgets/simple_emoji_picker.dart';
import '../widgets/video_message_preview.dart';
import '../widgets/chat_image_preview.dart';
import '../widgets/video_link_preview.dart';
import '../widgets/report_content_sheet.dart';
import '../widgets/message_request_view.dart';
import 'image_view_screen.dart';
import 'video_view_screen.dart';
import 'call_screen.dart';
import 'group_info_screen.dart';
import 'contact_info_screen.dart';
import 'user_profile_screen.dart';

const _mentionColor = Color(0xff4b819b);

class MentionTextEditingController extends TextEditingController {
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final baseStyle = style ?? const TextStyle();
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'@[a-zA-Z0-9_]+(?:\s\u200B[a-zA-Z0-9_]+)*');
    var start = 0;

    for (final match in pattern.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0)!.replaceAll('\u200B', ''),
          style: baseStyle.copyWith(
            color: _mentionColor,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
      start = match.end;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));

    return TextSpan(style: baseStyle, children: spans);
  }
}

class ChatScreen extends StatefulWidget {
  final ConversationModel conversation;
  final VoidCallback? onMessagesRead;
  final int? initialMessageId;
  final DateTime? initialMessageCreatedAt;
  final PendingSharedContent? initialSharedContent;
  final bool restoreBottomNavigationOnDispose;

  const ChatScreen({
    super.key,
    required this.conversation,
    this.onMessagesRead,
    this.initialMessageId,
    this.initialMessageCreatedAt,
    this.initialSharedContent,
    this.restoreBottomNavigationOnDispose = true,
  });

  static Route<bool> route({
    required ConversationModel conversation,
    VoidCallback? onMessagesRead,
    int? initialMessageId,
    DateTime? initialMessageCreatedAt,
    PendingSharedContent? initialSharedContent,
    bool restoreBottomNavigationOnDispose = true,
  }) {
    return PageRouteBuilder<bool>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, _, _) => ChatScreen(
        conversation: conversation,
        onMessagesRead: onMessagesRead,
        initialMessageId: initialMessageId,
        initialMessageCreatedAt: initialMessageCreatedAt,
        initialSharedContent: initialSharedContent,
        restoreBottomNavigationOnDispose: restoreBottomNavigationOnDispose,
      ),
      transitionsBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  bool? messageRequestPending;
  bool messageRequestBusy = false;
  bool messageRequestFailed = false;
  int messageRequestVersion = 0;

  final textController = MentionTextEditingController();
  final textFocusNode = FocusNode();
  final recorder = AudioRecorder();
  final picker = ImagePicker();
  final socket = SocketService.instance;
  final scrollController = ScrollController();

  late Future<List<MessageModel>> messagesFuture;
  List<MessageModel>? liveMessages;
  static const int messagePageSize = 20;
  bool loadingOlderMessages = false;
  bool loadingNewerMessages = false;
  bool refreshingMessagesAfterResume = false;
  bool hasMoreMessages = true;
  bool hasNewerMessages = false;
  bool showFloatingDate = false;
  bool showScrollDownButton = false;
  int initialUnreadCount = 0;
  int? initialUnreadMessageId;
  int unreadMessagesRemaining = 0;
  bool unreadMessagesViewed = false;
  bool positioningInitialUnreadMessages = false;
  bool initialUnreadPositionReady = false;
  bool initialUnreadPositionCancelled = false;
  String floatingDateText = '';
  Timer? floatingDateTimer;
  Timer? messageHighlightTimer;
  Future<void>? privateExitMarkReadFuture;
  int? highlightedMessageId;
  bool initialTargetPending = false;
  bool showingCachedMessages = false;
  double backSwipeOffset = 0;
  bool backSwipeActive = false;
  double inputAreaHeight = 86;
  final GlobalKey targetMessageKey = GlobalKey();
  final GlobalKey unreadMarkerKey = GlobalKey();

  int? currentUserId;
  bool sending = false;
  Set<String> onlineUsers = {};
  Map<String, DateTime> lastSeenMap = {};
  String? typingUserId;
  String? typingUserName;
  String? currentUsername;
  Timer? typingTimer;

  Future<bool> ensureInteractionAllowed() async {
    if (widget.conversation.isGroup ||
        widget.conversation.isSaved ||
        widget.conversation.userId == null) {
      return true;
    }
    try {
      final status = await SafetyService().getBlockStatus(
        widget.conversation.userId!,
      );
      if (!status.isBlocked || !mounted) return !status.isBlocked;

      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            context.tr(
              status.blockedMe
                  ? 'blocked_by_user_notice'
                  : 'blocked_by_me_notice',
            ),
          ),
          action: status.blockedByMe
              ? SnackBarAction(
                  label: context.tr('unblock'),
                  onPressed: () async {
                    await SafetyService().unblockUser(
                      widget.conversation.userId!,
                    );
                  },
                )
              : null,
        ),
      );
      return false;
    } catch (error) {
      debugPrint('BLOCK STATUS ERROR: $error');
      return true;
    }
  }

  bool isRecording = false;
  bool showEmojiPicker = false;
  bool gifSearchExpanded = false;
  bool gifPickerStartsOnGif = false;
  bool gifSearchKeyboardVisible = false;
  String? recordedAudioPath;
  DateTime? recordStartTime;
  int recordedDuration = 0;
  Timer? recordingTimer;
  String? selectedMediaPath;
  bool selectedMediaIsVideo = false;
  List<GallerySelectedMedia> selectedMediaItems = [];
  String? selectedFilePath;
  String? selectedFileName;
  bool selectedFileIsMusic = false;
  int selectedFileAudioDuration = 0;
  final List<_PendingMediaUpload> pendingMediaUploads = [];

  MessageModel? editingMessage;
  MessageModel? replyTo;
  MessageModel? forwardMessageData;
  List<GroupMemberModel> mentionMembers = const [];
  String? mentionQuery;
  bool loadingMentionMembers = false;

  static const String heartReaction = '\u2764\uFE0F';
  static const List<String> quickReactions = [
    heartReaction,
    '\u{1F602}',
    '\u{1F44D}',
    '\u{1F44E}',
    '\u{1F525}',
    '\u{1F44F}',
  ];

  ({String title, String? artist}) parseTrackInfo(String? fileName) {
    var name = (fileName ?? '').trim();
    if (name.isEmpty) return (title: context.tr('music'), artist: null);

    name = name.replaceFirst(RegExp(r'\.[a-zA-Z0-9]{2,5}$'), '');
    name = name.replaceAll(RegExp(r'[_]+'), ' ').trim();

    final parts = name.split(RegExp(r'\s+-\s+'));
    if (parts.length >= 2) {
      final artist = parts.first.trim();
      final title = parts.sublist(1).join(' - ').trim();
      return (
        title: title.isEmpty ? name : title,
        artist: artist.isEmpty ? null : artist,
      );
    }

    return (title: name, artist: null);
  }

  String musicMessageFileName(MusicPickerResult track) {
    final originalName = track.name.trim();
    final extensionMatch = RegExp(
      r'(\.[a-zA-Z0-9]{2,5})$',
    ).firstMatch(originalName);
    final extension = extensionMatch?.group(1) ?? '';

    String cleanPart(String? value) {
      var part = (value ?? '').trim();
      if (part.isEmpty ||
          part.toLowerCase() == '<unknown>' ||
          part.toLowerCase() == 'unknown') {
        return '';
      }
      part = part.replaceFirst(RegExp(r'\.[a-zA-Z0-9]{2,5}$'), '');
      return part
          .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]+'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }

    final title = cleanPart(track.title);
    final artist = cleanPart(track.artist);
    if (title.isEmpty) return originalName;

    final displayName = artist.isEmpty ? title : '$artist - $title';
    final maxStemLength = 180 - extension.length;
    final safeStem = displayName.length > maxStemLength
        ? displayName.substring(0, maxStemLength).trimRight()
        : displayName;
    return '$safeStem$extension';
  }

  Future<void> prepareMusicPlaylist(MessageModel selected) async {
    final service = AudioPlaybackService.instance;
    final fallback = MusicTrack(
      messageId: selected.id,
      conversationId: widget.conversation.id,
      url: ApiConfig.fileUrl(selected.file),
      title: parseTrackInfo(selected.fileName).title,
      duration: selected.audioDuration,
      createdAt: selected.createdAt,
      senderName: selected.displayName ?? selected.username,
      senderAvatarUrl: ApiConfig.fileUrl(selected.avatar),
    );

    try {
      final attachments = await ChatService().getConversationAttachments(
        widget.conversation.id,
      );
      final tracks = attachments
          .where(
            (item) =>
                item['file']?.toString().isNotEmpty == true &&
                (item['file_mime']?.toString() ?? '').startsWith('audio/'),
          )
          .map((item) {
            final info = parseTrackInfo(item['file_name']?.toString());
            return MusicTrack(
              messageId: int.tryParse('${item['id'] ?? 0}') ?? 0,
              conversationId: widget.conversation.id,
              url: ApiConfig.fileUrl(item['file']?.toString()),
              title: info.title,
              duration: int.tryParse('${item['audio_duration'] ?? 0}') ?? 0,
              createdAt:
                  DateTime.tryParse('${item['created_at'] ?? ''}')?.toLocal() ??
                  DateTime.now(),
              senderName:
                  item['display_name']?.toString() ??
                  item['username']?.toString(),
              senderAvatarUrl: ApiConfig.fileUrl(item['avatar']?.toString()),
            );
          })
          .toList();

      if (tracks.isNotEmpty) {
        service.setPlaylist(tracks, source: MusicQueueSource.chat);
        return;
      }
    } catch (error) {
      debugPrint('LOAD CHAT MUSIC PLAYLIST ERROR: $error');
    }

    service.setPlaylist([fallback], source: MusicQueueSource.chat);
  }

  double measureTextWidth(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();

    return painter.width;
  }

  double trackBubbleWidth(MessageModel message) {
    final screenWidth = MediaQuery.of(context).size.width;
    final minWidth = screenWidth * 0.4;
    final maxWidth = screenWidth * 0.8;
    final track = parseTrackInfo(message.fileName);

    final titleWidth = measureTextWidth(
      track.title,
      const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
    );
    final artistWidth = track.artist == null
        ? 0.0
        : measureTextWidth(
            track.artist!,
            const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          );

    final controlsMinWidth = screenWidth * 0.46;
    final contentWidth = [
      titleWidth,
      artistWidth,
      controlsMinWidth,
    ].reduce((a, b) => a > b ? a : b);

    return (contentWidth + 58).clamp(minWidth, maxWidth);
  }

  @override
  void initState() {
    super.initState();
    PushService.setActiveConversation(widget.conversation.id);
    highlightedMessageId = widget.initialMessageId;
    initialTargetPending = widget.initialMessageCreatedAt != null;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      BottomNavVisibilityService.hide();
      // A chat opened from a push can race with the Chats tab restoring its
      // navigation shell. Reapply after that initialization completes.
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (mounted) BottomNavVisibilityService.hide();
      });
    });
    scrollController.addListener(handleMessageScroll);
    loadCurrentUser();
    if (widget.conversation.isGroup || widget.conversation.isSaved) {
      messageRequestPending = false;
      loadMessages();
    } else {
      if (widget.conversation.messageRequest) messageRequestPending = true;
      checkMessageRequest();
    }
    markReactionNotificationsSeen();
    listenSocketEvents();
    applyInitialSharedContent();
  }

  Future<void> checkMessageRequest() async {
    final version = ++messageRequestVersion;
    try {
      final pending = await ChatService().getMessageRequest(
        widget.conversation.id,
        allowLegacy:
            messageRequestPending != true &&
            !widget.conversation.messageRequest,
      );
      if (!mounted || version != messageRequestVersion) return;
      setState(() {
        messageRequestFailed = false;
        messageRequestPending = pending;
        if (!pending) loadMessages();
      });
    } catch (_) {
      if (mounted && version == messageRequestVersion) {
        setState(() => messageRequestFailed = true);
      }
    }
  }

  Future<void> handleMessageRequestAction(String action) async {
    if (messageRequestBusy) return;
    if (action == 'ignore') {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      messageRequestBusy = true;
      messageRequestFailed = false;
    });
    messageRequestVersion++;
    final navigator = Navigator.of(context);
    try {
      await ChatService().resolveMessageRequest(widget.conversation.id, action);
      if (!mounted) return;
      unawaited(PushService.cancelMessageNotification(widget.conversation.id));
      widget.onMessagesRead?.call();
      if (action == 'block') {
        navigator.pop();
      } else {
        setState(() {
          messageRequestPending = false;
          loadMessages();
        });
      }
    } catch (_) {
      if (mounted) setState(() => messageRequestFailed = true);
    } finally {
      if (mounted) setState(() => messageRequestBusy = false);
    }
  }

  void handleMessageRequestResolved(dynamic data) {
    if (!mounted ||
        messageRequestBusy ||
        data is! Map ||
        '${data['conversationId']}' != '${widget.conversation.id}') {
      return;
    }
    if (data['action'] == 'block' &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    } else {
      checkMessageRequest();
    }
  }

  void applyInitialSharedContent() {
    final shared = widget.initialSharedContent;
    if (shared == null) return;

    final media = <GallerySelectedMedia>[];
    PendingSharedAttachment? document;
    for (final attachment in shared.attachments) {
      if (_isSharedImage(attachment) || _isSharedVideo(attachment)) {
        media.add(
          GallerySelectedMedia(
            path: attachment.path,
            isVideo: _isSharedVideo(attachment),
          ),
        );
      } else {
        document ??= attachment;
      }
    }

    if (shared.text != null && shared.text!.isNotEmpty) {
      textController.text = shared.text!;
    }
    if (media.isNotEmpty) {
      selectedMediaItems = media;
      selectedMediaPath = media.first.path;
      selectedMediaIsVideo = media.first.isVideo;
      return;
    }
    if (document != null) {
      selectedFilePath = document.path;
      selectedFileName = document.path.split(RegExp(r'[\\/]')).last;
      selectedFileIsMusic = _isSharedAudio(document);
    }
  }

  bool _isSharedImage(PendingSharedAttachment attachment) =>
      attachment.type.toLowerCase().contains('image') ||
      RegExp(
        r'\.(jpe?g|png|gif|webp|heic)$',
        caseSensitive: false,
      ).hasMatch(attachment.path);

  bool _isSharedVideo(PendingSharedAttachment attachment) =>
      attachment.type.toLowerCase().contains('video') ||
      RegExp(
        r'\.(mp4|mov|mkv|webm|avi)$',
        caseSensitive: false,
      ).hasMatch(attachment.path);

  bool _isSharedAudio(PendingSharedAttachment attachment) =>
      attachment.type.toLowerCase().contains('audio') ||
      RegExp(
        r'\.(mp3|m4a|aac|ogg|wav|flac)$',
        caseSensitive: false,
      ).hasMatch(attachment.path);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (messageRequestPending != false) {
        unawaited(checkMessageRequest());
      } else {
        unawaited(refreshMessagesAfterResume());
      }
      socket.connect().then((_) {
        socket.emit('joinConversation', widget.conversation.id);
      });
      if (mounted) setState(() {});
      return;
    }

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      socket.emit('leaveConversation', widget.conversation.id);
    }
  }

  Future<void> refreshMessagesAfterResume() async {
    if (refreshingMessagesAfterResume) return;
    final current = liveMessages;
    if (current == null || current.isEmpty) {
      loadMessages();
      if (mounted) setState(() {});
      return;
    }

    refreshingMessagesAfterResume = true;
    final hadClients = scrollController.hasClients;
    final oldPixels = hadClients ? scrollController.position.pixels : 0.0;
    final oldMaxExtent = hadClients
        ? scrollController.position.maxScrollExtent
        : 0.0;
    final wasAtLatest = !hasNewerMessages && (!hadClients || oldPixels <= 12);

    try {
      const resumePageSize = 100;
      final newer = await ChatService().getMessages(
        widget.conversation.id,
        after: current.last.createdAt,
        limit: resumePageSize,
      );
      if (!mounted) return;

      final existingIds = current.map((message) => message.id).toSet();
      final uniqueNewer = newer
          .where((message) => !existingIds.contains(message.id))
          .toList();
      if (uniqueNewer.isEmpty) return;

      setState(() {
        liveMessages = [...current, ...uniqueNewer];
        showingCachedMessages = false;
        hasNewerMessages = newer.length == resumePageSize;
        if (!wasAtLatest) showScrollDownButton = true;
      });

      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !scrollController.hasClients) return;
      if (wasAtLatest) {
        scrollController.jumpTo(0);
        unawaited(markConversationRead());
        return;
      }

      final extentDelta =
          scrollController.position.maxScrollExtent - oldMaxExtent;
      scrollController.jumpTo(
        (oldPixels + extentDelta).clamp(
          scrollController.position.minScrollExtent,
          scrollController.position.maxScrollExtent,
        ),
      );
    } catch (error) {
      debugPrint('REFRESH MESSAGES AFTER RESUME ERROR: $error');
    } finally {
      refreshingMessagesAfterResume = false;
    }
  }

  void loadMessages() {
    hasMoreMessages = true;
    hasNewerMessages = false;
    final targetCreatedAt = initialTargetPending
        ? widget.initialMessageCreatedAt
        : null;
    initialTargetPending = false;

    final initialLimit = widget.conversation.unreadCount >= messagePageSize
        ? widget.conversation.unreadCount + 1
        : messagePageSize;
    final olderFuture = ChatService().getMessages(
      widget.conversation.id,
      before: targetCreatedAt?.add(const Duration(milliseconds: 1)),
      limit: initialLimit,
    );

    final newerFuture = targetCreatedAt == null
        ? Future.value(<MessageModel>[])
        : ChatService().getMessages(
            widget.conversation.id,
            after: targetCreatedAt,
            limit: messagePageSize,
          );

    messagesFuture = Future.wait([olderFuture, newerFuture]).then((pages) {
      final older = pages[0];
      final newer = pages[1];
      final ids = <int>{};
      final items = [
        ...older,
        ...newer,
      ].where((message) => ids.add(message.id)).toList();

      liveMessages = items;
      showingCachedMessages =
          targetCreatedAt == null &&
          ChatService.usedCachedMessages(widget.conversation.id);
      hasMoreMessages = older.length == initialLimit;
      hasNewerMessages = newer.length == messagePageSize;

      if (!unreadMessagesViewed) {
        initialUnreadCount = widget.conversation.unreadCount
            .clamp(0, items.length)
            .toInt();
        if (initialUnreadMessageId == null && initialUnreadCount > 0) {
          initialUnreadMessageId = items[items.length - initialUnreadCount].id;
        }
        unreadMessagesRemaining = initialUnreadCount;
        positioningInitialUnreadMessages = initialUnreadCount > 0;
        initialUnreadPositionReady = initialUnreadCount == 0;
        initialUnreadPositionCancelled = false;
        if (initialUnreadCount > 0) _positionUnreadMarker();
      }

      if (highlightedMessageId != null) {
        messageHighlightTimer?.cancel();
        messageHighlightTimer = Timer(const Duration(seconds: 3), () {
          if (!mounted) return;
          setState(() => highlightedMessageId = null);
        });

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !scrollController.hasClients) return;

          final estimatedOffset = (newer.length * 80.0).clamp(
            0.0,
            scrollController.position.maxScrollExtent,
          );
          scrollController.jumpTo(estimatedOffset);

          WidgetsBinding.instance.addPostFrameCallback((_) {
            final targetContext = targetMessageKey.currentContext;
            if (!mounted || targetContext == null) return;
            Scrollable.ensureVisible(
              targetContext,
              alignment: 0.5,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
            );
          });
        });
      }

      return items;
    });
  }

  void _positionUnreadMarker() {
    void revealMarker() {
      if (!mounted ||
          initialUnreadPositionCancelled ||
          unreadMarkerKey.currentContext == null) {
        return;
      }
      Scrollable.ensureVisible(
        unreadMarkerKey.currentContext!,
        alignment: 0.25,
        duration: Duration.zero,
      );
      if (!initialUnreadPositionReady) {
        setState(() => initialUnreadPositionReady = true);
      }

      // A short conversation does not generate a scroll event: the newest
      // message is already visible when the chat opens. Mark it as read
      // straight away, while keeping the scroll-to-latest rule for long chats.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            initialUnreadPositionCancelled ||
            !scrollController.hasClients) {
          return;
        }

        final shortConversationAtLatest =
            scrollController.position.maxScrollExtent <= 12;
        // The unread marker has just been placed in view. With exactly one
        // unread message in the newest loaded page, that message is already
        // visible even if ListView has a little spare bottom padding. Do not
        // make the user scroll that empty area merely to mark it as read.
        final singleVisibleUnreadMessage =
            initialUnreadCount == 1 && !hasNewerMessages;
        if (!shortConversationAtLatest && !singleVisibleUnreadMessage) {
          return;
        }

        setState(() {
          positioningInitialUnreadMessages = false;
          initialUnreadPositionCancelled = true;
          if (singleVisibleUnreadMessage) {
            unreadMessagesRemaining = 0;
            unreadMessagesViewed = true;
          }
        });
        if (singleVisibleUnreadMessage) {
          unawaited(markConversationRead());
        } else {
          updateUnreadMessagesProgress();
        }
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => revealMarker());
    Future<void>.delayed(const Duration(milliseconds: 700), revealMarker);
    Future<void>.delayed(const Duration(milliseconds: 1500), revealMarker);
    Future<void>.delayed(const Duration(milliseconds: 2600), () {
      revealMarker();
      if (mounted && !initialUnreadPositionCancelled) {
        setState(() => positioningInitialUnreadMessages = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) updateUnreadMessagesProgress();
        });
      }
    });
  }

  void handleMessageScroll() {
    if (!scrollController.hasClients) return;

    updateFloatingScrollDate();
    updateScrollDownButton();
    updateUnreadMessagesProgress();

    if (liveMessages == null || liveMessages!.isEmpty) return;

    final position = scrollController.position;
    if (!loadingOlderMessages &&
        hasMoreMessages &&
        position.pixels >= position.maxScrollExtent - 240) {
      loadOlderMessages();
    }

    if (!loadingNewerMessages && hasNewerMessages && position.pixels <= 240) {
      loadNewerMessages();
    }
  }

  void updateScrollDownButton() {
    final nextVisible =
        hasNewerMessages || scrollController.position.pixels > 260;
    if (nextVisible == showScrollDownButton) return;
    setState(() {
      showScrollDownButton = nextVisible;
    });
  }

  void updateUnreadMessagesProgress() {
    if (initialUnreadCount == 0 ||
        unreadMessagesViewed ||
        positioningInitialUnreadMessages) {
      return;
    }
    final atLatest = scrollController.position.pixels <= 12;
    final calculatedRemaining =
        (atLatest
                ? 0
                : (scrollController.position.pixels / 72).ceil().clamp(
                    1,
                    initialUnreadCount,
                  ))
            .toInt();
    final nextRemaining = calculatedRemaining < unreadMessagesRemaining
        ? calculatedRemaining
        : unreadMessagesRemaining;
    if (nextRemaining == unreadMessagesRemaining) return;
    setState(() {
      unreadMessagesRemaining = nextRemaining;
      if (atLatest) unreadMessagesViewed = true;
    });
    if (atLatest) unawaited(markConversationRead());
  }

  Future<void> scrollToLatestMessage() async {
    if (hasNewerMessages) {
      final latest = await ChatService().getMessages(
        widget.conversation.id,
        limit: messagePageSize,
      );
      if (!mounted) return;

      setState(() {
        liveMessages = latest;
        hasMoreMessages = latest.length == messagePageSize;
        hasNewerMessages = false;
      });
      await WidgetsBinding.instance.endOfFrame;
    }

    if (!scrollController.hasClients) return;
    await scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void updateFloatingScrollDate() {
    final messages = liveMessages;
    if (messages == null || messages.isEmpty) return;

    final estimatedIndex = (scrollController.position.pixels / 72).round();
    final clampedIndex = estimatedIndex.clamp(0, messages.length - 1);
    final message = messages[messages.length - 1 - clampedIndex];
    final nextText = formatMessageDateLabel(message.createdAt);

    floatingDateTimer?.cancel();
    floatingDateTimer = Timer(const Duration(milliseconds: 850), () {
      if (!mounted) return;
      setState(() {
        showFloatingDate = false;
      });
    });

    if (showFloatingDate && floatingDateText == nextText) return;

    setState(() {
      floatingDateText = nextText;
      showFloatingDate = true;
    });
  }

  Future<void> loadOlderMessages() async {
    final current = liveMessages;
    if (current == null || current.isEmpty || loadingOlderMessages) return;

    setState(() {
      loadingOlderMessages = true;
    });

    try {
      final older = await ChatService().getMessages(
        widget.conversation.id,
        before: current.first.createdAt,
        limit: messagePageSize,
      );

      if (!mounted) return;

      setState(() {
        final existingIds = current.map((message) => message.id).toSet();
        final uniqueOlder = older
            .where((message) => !existingIds.contains(message.id))
            .toList();
        liveMessages = [...uniqueOlder, ...current];
        hasMoreMessages = older.length == messagePageSize;
        loadingOlderMessages = false;
      });
    } catch (error) {
      debugPrint('LOAD OLDER MESSAGES ERROR: $error');
      if (!mounted) return;
      setState(() {
        loadingOlderMessages = false;
      });
    }
  }

  Future<void> loadNewerMessages() async {
    final current = liveMessages;
    if (current == null || current.isEmpty || loadingNewerMessages) return;

    final oldPixels = scrollController.hasClients
        ? scrollController.position.pixels
        : 0.0;
    final oldMaxExtent = scrollController.hasClients
        ? scrollController.position.maxScrollExtent
        : 0.0;

    setState(() => loadingNewerMessages = true);

    try {
      final newer = await ChatService().getMessages(
        widget.conversation.id,
        after: current.last.createdAt,
        limit: messagePageSize,
      );
      if (!mounted) return;

      setState(() {
        final existingIds = current.map((message) => message.id).toSet();
        final uniqueNewer = newer
            .where((message) => !existingIds.contains(message.id))
            .toList();
        liveMessages = [...current, ...uniqueNewer];
        hasNewerMessages = newer.length == messagePageSize;
        loadingNewerMessages = false;
      });

      await WidgetsBinding.instance.endOfFrame;
      if (!scrollController.hasClients) return;
      final extentDelta =
          scrollController.position.maxScrollExtent - oldMaxExtent;
      scrollController.jumpTo(
        (oldPixels + extentDelta).clamp(
          scrollController.position.minScrollExtent,
          scrollController.position.maxScrollExtent,
        ),
      );
    } catch (error) {
      debugPrint('LOAD NEWER MESSAGES ERROR: $error');
      if (!mounted) return;
      setState(() => loadingNewerMessages = false);
    }
  }

  void insertEmoji(String emoji) {
    final value = textController.value;
    final selection = value.selection;
    final start = selection.start < 0 ? value.text.length : selection.start;
    final end = selection.end < 0 ? value.text.length : selection.end;
    final nextText = value.text.replaceRange(start, end, emoji);

    textController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
    setState(() {});
    handleTextChanged(nextText);
  }

  void toggleEmojiPicker() {
    if (showEmojiPicker) {
      setState(() {
        showEmojiPicker = false;
        gifSearchExpanded = false;
        gifPickerStartsOnGif = false;
        gifSearchKeyboardVisible = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        textFocusNode.requestFocus();
        SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      showEmojiPicker = true;
      gifPickerStartsOnGif = false;
    });
  }

  void openGifPicker() {
    FocusScope.of(context).unfocus();
    setState(() {
      showEmojiPicker = true;
      gifPickerStartsOnGif = true;
    });
  }

  void openExpandedGifSearch(List<GiphyGif> _) {
    FocusScope.of(context).unfocus();
    setState(() {
      showEmojiPicker = true;
      gifSearchExpanded = true;
      // The expanded search requests focus immediately. Keeping this state
      // separate from MediaQuery avoids stale keyboard insets on Android.
      gifSearchKeyboardVisible = true;
    });
  }

  bool closeExpandedGifSearch() {
    if (!gifSearchExpanded) return false;
    if (gifSearchKeyboardVisible) {
      FocusScope.of(context).unfocus();
      setState(() => gifSearchKeyboardVisible = false);
      return true;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      gifSearchExpanded = false;
      gifSearchKeyboardVisible = false;
      // Keep the compact picker open after leaving full-screen GIF search.
      // The following Back press closes it and returns to the plain chat.
      showEmojiPicker = true;
    });
    return true;
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!gifSearchExpanded) return;
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return;
    final isVisible = views.first.viewInsets.bottom > 0;
    gifSearchKeyboardVisible = isVisible;
  }

  void hideInputs() {
    FocusScope.of(context).unfocus();
    if (showEmojiPicker) {
      setState(() {
        showEmojiPicker = false;
      });
    }
  }

  bool closeEmojiPickerIfOpen() {
    if (!showEmojiPicker) return false;
    FocusScope.of(context).unfocus();
    setState(() {
      showEmojiPicker = false;
      gifSearchExpanded = false;
      gifSearchKeyboardVisible = false;
    });
    return true;
  }

  Future<T?> runWithoutKeyboardRestore<T>(Future<T?> Function() action) async {
    FocusManager.instance.primaryFocus?.unfocus();
    textFocusNode.unfocus();
    textFocusNode.canRequestFocus = false;

    try {
      return await action();
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (mounted) {
        textFocusNode.canRequestFocus = true;
      }
    }
  }

  Future<void> markConversationRead() async {
    if (messageRequestPending != false) return;
    try {
      await PushService.cancelMessageNotification(widget.conversation.id);
    } catch (e) {
      debugPrint('CANCEL MESSAGE NOTIFICATION ERROR: $e');
    }

    try {
      await ChatService().markAsRead(widget.conversation.id);
      widget.onMessagesRead?.call();
    } catch (e) {
      debugPrint('MARK CONVERSATION READ ERROR: $e');
    }
  }

  Future<void> markReactionNotificationsSeen() async {
    try {
      await ChatService().markReactionsAsSeen(widget.conversation.id);
      widget.onMessagesRead?.call();
    } catch (e) {
      debugPrint('MARK REACTIONS SEEN ERROR: $e');
    }
  }

  Future<void> openChatImageGallery(MessageModel message) async {
    final selectedUrl = ApiConfig.fileUrl(message.image);
    List<String> images = [selectedUrl];

    try {
      final paths = await ChatService().getConversationImages(
        widget.conversation.id,
      );
      final loadedImages = paths.map(ApiConfig.fileUrl).toList();
      if (loadedImages.isNotEmpty) images = loadedImages;
    } catch (e) {
      debugPrint('LOAD CHAT IMAGE GALLERY ERROR: $e');
    }

    if (!mounted) return;
    final initialIndex = images.indexOf(selectedUrl);
    Navigator.of(context, rootNavigator: true).push(
      ImageViewScreen.route(
        ImageViewScreen(
          imageUrl: selectedUrl,
          imageUrls: images,
          initialIndex: initialIndex < 0 ? 0 : initialIndex,
        ),
      ),
    );
  }

  bool isGifMessage(MessageModel message) {
    return isGifPath(message.image);
  }

  bool isGifPath(String? path) {
    if (path == null || path.isEmpty) return false;
    return path.split('?').first.toLowerCase().endsWith('.gif');
  }

  /// Leaving a private conversation means the user has finished reviewing it.
  /// This is deliberately independent from the scroll position; group chats
  /// keep their existing scroll-to-latest behaviour.
  Future<void> markPrivateConversationReadOnExit() {
    if (widget.conversation.isGroup) return Future.value();
    return privateExitMarkReadFuture ??= markConversationRead();
  }

  void handleChatBackNavigation() {
    if (closeExpandedGifSearch()) return;
    if (closeEmojiPickerIfOpen()) return;
  }

  Future<void> loadCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();

    setState(() {
      currentUserId = int.tryParse(prefs.getString('userId') ?? '');
      currentUsername = prefs.getString('username');
    });

    socket.connect().then((_) {
      socket.emit('joinConversation', widget.conversation.id);
      socket.emit('getOnlineUsers', {});
    });
  }

  void listenSocketEvents() {
    socket.listen('onlineUsers', handleOnlineUsers);
    socket.listen('userOnline', handleUserOnline);
    socket.listen('userOffline', handleUserOffline);
    socket.listen('typing', handleTyping);
    socket.listen('stopTyping', handleStopTyping);
    socket.listen('newMessage', handleNewMessage);
    socket.listen('messageRequestResolved', handleMessageRequestResolved);
    socket.listen('messageDeleted', handleMessageDeleted);
    socket.listen('messageReactionUpdated', handleMessageReactionUpdated);
    socket.listen('messagesRead', handleMessagesRead);
    socket.listen('messagesDelivered', handleMessagesDelivered);
    socket.listen('conversationCleared', handleConversationCleared);
    socket.listen('conversationDeleted', handleConversationCleared);
  }

  String? myReactionFor(MessageModel message) {
    for (final item in message.reactions) {
      if (item.reactedByMe) return item.reaction;
    }

    return null;
  }

  List<MessageReactionModel> normalizeReactionUpdate(
    MessageModel message,
    List reactions,
    int? actorUserId,
    String? actorReaction,
  ) {
    final previousMyReaction = myReactionFor(message);
    final nextMyReaction = actorUserId == currentUserId
        ? actorReaction
        : previousMyReaction;

    return reactions
        .whereType<Map>()
        .map((item) {
          final reaction = MessageReactionModel.fromJson(
            Map<String, dynamic>.from(item),
          );

          return MessageReactionModel(
            reaction: reaction.reaction,
            count: reaction.count,
            reactedByMe: nextMyReaction == reaction.reaction,
            users: reaction.users,
          );
        })
        .where((item) => item.reaction.isNotEmpty && item.count > 0)
        .toList();
  }

  void handleMessageReactionUpdated(dynamic data) {
    if (!mounted || data is! Map) return;
    if ('${data['conversationId']}' != '${widget.conversation.id}') return;

    final messageId = int.tryParse('${data['messageId']}');
    final actorUserId = int.tryParse('${data['userId']}');
    final actorReaction = data['reaction'] == null
        ? null
        : '${data['reaction']}';
    final reactions = data['reactions'];

    if (messageId == null || reactions is! List) return;

    setState(() {
      liveMessages = (liveMessages ?? <MessageModel>[]).map((message) {
        if (message.id != messageId) return message;

        return message.copyWith(
          reactions: normalizeReactionUpdate(
            message,
            reactions,
            actorUserId,
            actorReaction,
          ),
        );
      }).toList();
    });
  }

  void handleNewMessage(dynamic data) {
    if (!mounted || data is! Map) return;
    if ('${data['conversationId']}' != '${widget.conversation.id}') return;
    if (data['messageRequest'] == true) {
      messageRequestVersion++;
      setState(() => messageRequestPending = true);
      return;
    }
    if (data['message'] is! Map) return;

    final message = MessageModel.fromJson(
      Map<String, dynamic>.from(data['message']),
    );

    addMessageToLiveList(message);

    if (message.senderId != currentUserId) {
      if (scrollController.hasClients &&
          scrollController.position.pixels <= 12) {
        markConversationRead();
      } else {
        setState(() {
          initialUnreadMessageId ??= message.id;
          initialUnreadCount++;
          unreadMessagesRemaining++;
          unreadMessagesViewed = false;
        });
      }
    }
  }

  void addMessageToLiveList(MessageModel message, {bool revealLatest = false}) {
    setState(() {
      final current = [...(liveMessages ?? <MessageModel>[])];
      final existingIndex = current.indexWhere(
        (item) =>
            item.id == message.id ||
            (message.clientMessageId != null &&
                item.clientMessageId == message.clientMessageId),
      );

      if (existingIndex == -1) {
        current.add(message);
      } else {
        current[existingIndex] = message;
      }

      liveMessages = current;
    });

    if (revealLatest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(scrollToLatestMessage());
      });
    }
  }

  void handleMessageDeleted(dynamic data) {
    if (!mounted || data is! Map) return;
    if ('${data['conversationId']}' != '${widget.conversation.id}') return;

    final messageId = int.tryParse('${data['messageId']}');
    if (messageId == null) return;

    removeMessageFromLiveList(messageId);
  }

  void handleConversationCleared(dynamic data) {
    if (!mounted || data is! Map) return;
    if ('${data['conversationId']}' != '${widget.conversation.id}') return;

    setState(() {
      liveMessages = [];
      hasMoreMessages = false;
    });
  }

  Future<bool> confirmSavedChatAction({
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

  Future<void> showSavedChatOptions() async {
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
      final confirmed = await confirmSavedChatAction(
        title: context.tr('clear_chat'),
        message: context.tr('clear_chat_confirm'),
        confirmText: context.tr('clear'),
      );
      if (!confirmed || !mounted) return;

      try {
        await ChatService().clearConversation(widget.conversation.id);
        if (!mounted) return;
        setState(() {
          liveMessages = [];
          hasMoreMessages = false;
        });
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
      return;
    }

    if (action == 'delete') {
      final confirmed = await confirmSavedChatAction(
        title: context.tr('delete_chat'),
        message: context.tr('delete_chat_confirm'),
        confirmText: context.tr('delete'),
        destructive: true,
      );
      if (!confirmed || !mounted) return;

      try {
        await ChatService().deleteConversation(widget.conversation);
        if (!mounted) return;
        Navigator.of(context).pop(true);
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  void removeMessageFromLiveList(int messageId) {
    setState(() {
      liveMessages = (liveMessages ?? <MessageModel>[])
          .where((message) => message.id != messageId)
          .toList();
    });
  }

  void handleMessagesRead(dynamic data) {
    updateMessageStatuses(data, 'read');
  }

  void handleMessagesDelivered(dynamic data) {
    updateMessageStatuses(data, 'delivered', onlyIfSent: true);
  }

  void updateMessageStatuses(
    dynamic data,
    String status, {
    bool onlyIfSent = false,
  }) {
    if (!mounted || data is! Map) return;
    if ('${data['conversationId']}' != '${widget.conversation.id}') return;

    final ids = data['messageIds'];
    if (ids is! List) return;

    final idSet = ids.map((id) => int.tryParse('$id')).whereType<int>().toSet();

    setState(() {
      liveMessages = (liveMessages ?? <MessageModel>[]).map((message) {
        if (!idSet.contains(message.id)) return message;
        if (onlyIfSent && message.status != 'sent') return message;
        return message.copyWith(status: status);
      }).toList();
    });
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
      lastSeenMap.remove(userId);
    });
  }

  void handleUserOffline(dynamic data) {
    if (!mounted || data is! Map) return;

    final userId = data['userId']?.toString();
    if (userId == null) return;

    final lastSeen = DateTime.tryParse('${data['lastSeen'] ?? ''}');

    setState(() {
      onlineUsers.remove(userId);
      if (lastSeen != null) {
        lastSeenMap[userId] = lastSeen;
      }
    });
  }

  void handleTyping(dynamic data) {
    if (!mounted || data is! Map) return;

    if ('${data['conversationId']}' != '${widget.conversation.id}') return;

    final userId = data['userId']?.toString();
    if (userId == null || userId == currentUserId?.toString()) return;

    setState(() {
      typingUserId = userId;
      final displayName = '${data['displayName'] ?? ''}'.trim();
      typingUserName = displayName.isEmpty ? null : displayName;
    });
  }

  void handleStopTyping(dynamic data) {
    if (!mounted || data is! Map) return;

    if ('${data['conversationId']}' != '${widget.conversation.id}') return;

    final userId = data['userId']?.toString();

    if (userId == null || typingUserId == userId) {
      setState(() {
        typingUserId = null;
        typingUserName = null;
      });
    }
  }

  void handleTextChanged(String value) {
    updateMentionSuggestions(value);
    setState(() {});

    if (currentUserId == null) return;

    socket.emit('typing', {
      'conversationId': widget.conversation.id,
      'userId': currentUserId,
      'displayName': currentUsername ?? '',
    });

    typingTimer?.cancel();
    typingTimer = Timer(const Duration(milliseconds: 1200), () {
      socket.emit('stopTyping', {
        'conversationId': widget.conversation.id,
        'userId': currentUserId,
      });
    });
  }

  void updateMentionSuggestions(String value) {
    if (!widget.conversation.isGroup) return;
    final match = RegExp(r'(?:^|\s)@([a-zA-Z0-9_ ]*)$').firstMatch(value);
    final nextQuery = match?.group(1)?.replaceAll('\u200B', '').toLowerCase();
    if (nextQuery == null) {
      if (mentionQuery != null) setState(() => mentionQuery = null);
      return;
    }

    if (mentionQuery != nextQuery) setState(() => mentionQuery = nextQuery);
    if (mentionMembers.isEmpty && !loadingMentionMembers) {
      unawaited(loadMentionMembers());
    }
  }

  Future<void> loadMentionMembers() async {
    if (!widget.conversation.isGroup || loadingMentionMembers) return;
    setState(() => loadingMentionMembers = true);
    try {
      final group = await GroupService().getGroupInfo(widget.conversation.id);
      if (!mounted) return;
      setState(() => mentionMembers = group.members);
    } catch (error) {
      debugPrint('GROUP MENTION MEMBERS ERROR: $error');
    } finally {
      if (mounted) setState(() => loadingMentionMembers = false);
    }
  }

  void insertMention(String username) {
    final value = textController.value;
    final match = RegExp(r'(?:^|\s)@([a-zA-Z0-9_ ]*)$').firstMatch(value.text);
    if (match == null) return;
    final matchedText = match.group(0)!;
    final start = match.start + (matchedText.startsWith(' ') ? 1 : 0);
    final mention = '@${username.replaceAll(' ', ' \u200B')} ';
    final nextText = value.text.replaceRange(start, value.text.length, mention);
    textController.value = value.copyWith(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + mention.length),
    );
    setState(() => mentionQuery = null);
    textFocusNode.requestFocus();
  }

  String formatLastSeen(DateTime? value) {
    if (value == null) return '';

    final local = value.toLocal();
    final now = DateTime.now();
    final diff = now.difference(local);

    if (diff.inMinutes < 1) return 'last seen just now';
    if (diff.inMinutes < 60) return 'last seen ${diff.inMinutes} min ago';
    if (diff.inHours < 24) return 'last seen ${diff.inHours} h ago';

    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');

    return 'last seen $day.$month at $hour:$minute';
  }

  String chatStatusText() {
    if (widget.conversation.isSaved) return '';
    if (widget.conversation.isGroup) {
      if (typingUserId != null) {
        final name = typingUserName?.trim();
        return context
            .tr('group_user_typing')
            .replaceFirst('{name}', name?.isNotEmpty == true ? name! : '...');
      }
      return context.tr('group_chat');
    }

    final userId = widget.conversation.userId?.toString();
    if (userId == null) return '';

    if (typingUserId == userId) return context.tr('typing');
    if (onlineUsers.contains(userId)) return context.tr('online');

    return formatLastSeen(lastSeenMap[userId] ?? widget.conversation.lastSeen);
  }

  bool get peerIsOnline {
    if (widget.conversation.isSaved) return false;
    final userId = widget.conversation.userId?.toString();
    return userId != null && onlineUsers.contains(userId);
  }

  String messagePreview(MessageModel message) {
    final visibleText = visibleMessageBody(message.text);
    final callEvent = CallEventInfo.tryParse(visibleText);
    if (callEvent != null) return callEventTitle(callEvent);
    if (isGifMessage(message)) return 'GIF';
    if (visibleText.isNotEmpty) return visibleText;
    if (message.image != null) return context.tr('photo');
    if (message.video != null) return context.tr('video');
    if (message.audio != null) return context.tr('audio');
    if (message.file != null) {
      final name = message.fileName;
      if ((message.fileMime ?? '').startsWith('audio/')) {
        return name?.isNotEmpty == true ? name! : context.tr('music');
      }
      return name?.isNotEmpty == true ? name! : context.tr('file');
    }
    return '';
  }

  String messageAuthor(MessageModel message) {
    return message.displayName ?? message.username ?? 'User';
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

  String callEventTitle(CallEventInfo event) {
    if (event.status == 'missed' ||
        event.status == 'rejected' ||
        event.status == 'canceled') {
      return event.isOutgoingFor(currentUserId)
          ? context.tr('canceled_call')
          : context.tr('missed_call');
    }
    return event.isIncomingFor(currentUserId)
        ? context.tr('incoming_call')
        : context.tr('outgoing_call');
  }

  Color callEventAccent(CallEventInfo event) {
    if ((event.status == 'missed' ||
            event.status == 'rejected' ||
            event.status == 'canceled') &&
        !event.isOutgoingFor(currentUserId)) {
      return const Color(0xffef4444);
    }
    if (event.isOutgoingFor(currentUserId)) {
      return const Color(0xff2f80ed);
    }
    return const Color(0xff22c55e);
  }

  IconData callEventDirectionIcon(CallEventInfo event) {
    if (event.status == 'missed') return Icons.south_west;
    if (event.isOutgoingFor(currentUserId)) return Icons.north_east;
    return Icons.south_west;
  }

  Future<void> startCallFromHistory(CallEventInfo event) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final canStart = await FullScreenCallPermissionService.prepareOutgoingCall(
      context,
    );
    if (!canStart || !navigator.mounted) return;

    navigator.push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CallScreen(
          conversation: widget.conversation,
          isVideo: event.isVideo,
        ),
      ),
    );
  }

  Future<void> pickMedia() async {
    final file = await picker.pickMedia(
      imageQuality: 78,
      maxWidth: 1600,
      maxHeight: 1600,
    );

    if (file == null || sending) return;

    final lowerPath = file.path.toLowerCase();

    final isVideo =
        lowerPath.endsWith('.mp4') ||
        lowerPath.endsWith('.mov') ||
        lowerPath.endsWith('.m4v') ||
        lowerPath.endsWith('.avi') ||
        lowerPath.endsWith('.webm');

    setState(() {
      selectedMediaPath = file.path;
      selectedMediaIsVideo = isVideo;
      selectedMediaItems = [
        GallerySelectedMedia(path: file.path, isVideo: isVideo),
      ];
      selectedFilePath = null;
      selectedFileName = null;
      selectedFileIsMusic = false;
    });
  }

  Future<void> pickMediaFromGallerySheet() async {
    if (sending) return;

    final result = await runWithoutKeyboardRestore<GalleryPickerResult>(
      () => showModalBottomSheet<GalleryPickerResult>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => const GalleryPickerSheet(),
      ),
    );

    if (!mounted || result == null) return;

    if (result.action == GalleryPickerAction.camera) {
      final file = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 78,
      );
      if (!mounted || file == null || sending) return;

      setState(() {
        selectedMediaPath = file.path;
        selectedMediaIsVideo = false;
        selectedMediaItems = [
          GallerySelectedMedia(path: file.path, isVideo: false),
        ];
        selectedFilePath = null;
        selectedFileName = null;
        selectedFileIsMusic = false;
      });
      return;
    }

    final items = result.media;
    if (items.isEmpty) return;

    setState(() {
      selectedMediaItems = items;
      selectedMediaPath = items.first.path;
      selectedMediaIsVideo = items.first.isVideo;
      selectedFilePath = null;
      selectedFileName = null;
      selectedFileIsMusic = false;
    });
  }

  Future<void> pickFileAttachment({required bool music}) async {
    if (sending) return;

    final result = await FilePicker.platform.pickFiles(
      type: music ? FileType.audio : FileType.any,
      allowMultiple: false,
      withData: false,
    );

    final file = result?.files.single;
    final path = file?.path;
    if (file == null || path == null) return;

    final uploadPath = await _prepareFileForUpload(path, file.name);
    if (!mounted || uploadPath == null) return;

    setState(() {
      selectedFilePath = uploadPath;
      selectedFileName = file.name;
      selectedFileIsMusic = music;
      selectedFileAudioDuration = 0;
      selectedMediaPath = null;
      selectedMediaIsVideo = false;
      selectedMediaItems = [];
    });
  }

  Future<String?> _prepareFileForUpload(String path, String name) async {
    try {
      if (!Platform.isAndroid) return path;
      final preparedPath = await const MethodChannel('freedom/pip')
          .invokeMethod<String>('prepareFileForUpload', {
            'path': path,
            'name': name,
          });
      return preparedPath?.isNotEmpty == true ? preparedPath : null;
    } catch (error) {
      debugPrint('PREPARE FILE UPLOAD ERROR: $error');
      return null;
    }
  }

  Future<void> pickFileFromSheet() async {
    if (sending) return;

    final result = await runWithoutKeyboardRestore<FilePickerSheetResult>(
      () => showModalBottomSheet<FilePickerSheetResult>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => const FilePickerSheet(),
      ),
    );

    if (!mounted || result == null) return;

    if (result.action == FilePickerSheetAction.browse) {
      await pickFileAttachment(music: false);
      return;
    }

    final path = result.path;
    if (path == null) return;

    setState(() {
      selectedFilePath = path;
      selectedFileName = result.name ?? path.split('/').last;
      selectedFileIsMusic = false;
      selectedMediaPath = null;
      selectedMediaIsVideo = false;
      selectedMediaItems = [];
    });
  }

  Future<void> pickMusicFromLibrary() async {
    if (sending) return;

    final result = await runWithoutKeyboardRestore<MusicPickerResult>(
      () => showModalBottomSheet<MusicPickerResult>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => const MusicPickerSheet(),
      ),
    );

    if (!mounted || result == null) return;

    final messageFileName = musicMessageFileName(result);

    setState(() {
      selectedFilePath = result.path;
      selectedFileName = messageFileName;
      selectedFileIsMusic = true;
      selectedFileAudioDuration = result.durationSeconds;
      selectedMediaPath = null;
      selectedMediaIsVideo = false;
      selectedMediaItems = [];
    });
  }

  Future<void> showAttachmentPicker() async {
    FocusScope.of(context).unfocus();
    if (showEmojiPicker) {
      setState(() => showEmojiPicker = false);
    }

    final result = await runWithoutKeyboardRestore<Object>(
      () => showModalBottomSheet<Object>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => const AttachmentPickerSheet(),
      ),
    );

    if (!mounted || result == null) return;

    if (result is GalleryPickerResult) {
      if (result.action == GalleryPickerAction.camera) {
        final file = await picker.pickImage(
          source: ImageSource.camera,
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 78,
        );
        if (!mounted || file == null || sending) return;

        setState(() {
          selectedMediaPath = file.path;
          selectedMediaIsVideo = false;
          selectedMediaItems = [
            GallerySelectedMedia(path: file.path, isVideo: false),
          ];
          selectedFilePath = null;
          selectedFileName = null;
          selectedFileIsMusic = false;
        });
        return;
      }

      final items = result.media;
      if (items.isEmpty) return;

      setState(() {
        selectedMediaItems = items;
        selectedMediaPath = items.first.path;
        selectedMediaIsVideo = items.first.isVideo;
        selectedFilePath = null;
        selectedFileName = null;
        selectedFileIsMusic = false;
      });
      return;
    }

    if (result is MusicPickerResult) {
      final uploadPath = await _prepareFileForUpload(result.path, result.name);
      if (!mounted || uploadPath == null) return;
      final messageFileName = musicMessageFileName(result);
      setState(() {
        selectedFilePath = uploadPath;
        selectedFileName = messageFileName;
        selectedFileIsMusic = true;
        selectedFileAudioDuration = result.durationSeconds;
        selectedMediaPath = null;
        selectedMediaIsVideo = false;
        selectedMediaItems = [];
      });
      return;
    }

    if (result is FilePickerSheetResult) {
      if (result.action == FilePickerSheetAction.browse) {
        await pickFileAttachment(music: false);
        return;
      }

      final path = result.path;
      if (path == null) return;

      final name = result.name ?? path.split('/').last;
      final uploadPath = await _prepareFileForUpload(path, name);
      if (!mounted || uploadPath == null) return;

      setState(() {
        selectedFilePath = uploadPath;
        selectedFileName = name;
        selectedFileIsMusic = false;
        selectedMediaPath = null;
        selectedMediaIsVideo = false;
        selectedMediaItems = [];
      });
    }
  }

  Future<void> sendSelectedAttachment() async {
    final mediaItems = selectedMediaItems;
    final filePath = selectedMediaPath;
    final documentPath = selectedFilePath;
    if ((mediaItems.isEmpty && filePath == null && documentPath == null) ||
        sending) {
      return;
    }

    // Lock immediately so repeated taps cannot queue parallel uploads while
    // the permission/block-status check is still awaiting a response.
    setState(() {
      sending = true;
      mentionQuery = null;
    });
    if (!await ensureInteractionAllowed()) {
      if (mounted) {
        setState(() {
          sending = false;
        });
      }
      return;
    }

    final caption = textController.text.trim();
    final selectedReply = replyTo;
    final attachmentText = composeReplyText(selectedReply, caption);
    final mediaQueue = mediaItems.isNotEmpty
        ? mediaItems
        : filePath != null
        ? [GallerySelectedMedia(path: filePath, isVideo: selectedMediaIsVideo)]
        : const <GallerySelectedMedia>[];
    final queuedUploads = <_PendingMediaUpload>[];
    final mediaBatchBaseId = mediaQueue.length > 1
        ? '${currentUserId ?? 0}-${DateTime.now().microsecondsSinceEpoch}'
        : null;

    for (var i = 0; i < mediaQueue.length; i++) {
      final item = mediaQueue[i];
      final sourceSize = await File(item.path).length().catchError((_) => 0);
      final aspectRatio = item.isVideo
          ? await readLocalVideoAspectRatio(item.path)
          : 1.5;
      queuedUploads.add(
        _PendingMediaUpload(
          id: '${DateTime.now().microsecondsSinceEpoch}-$i',
          path: item.path,
          isVideo: item.isVideo,
          caption: i == 0 ? caption : '',
          totalBytes: sourceSize,
          aspectRatio: aspectRatio,
        ),
      );
    }

    setState(() {
      pendingMediaUploads.addAll(queuedUploads);
      if (queuedUploads.isNotEmpty) {
        selectedMediaPath = null;
        selectedMediaIsVideo = false;
        selectedMediaItems = [];
        textController.clear();
      }
      mentionQuery = null;
    });

    try {
      if (mediaQueue.isNotEmpty) {
        for (var i = 0; i < mediaQueue.length; i++) {
          final item = mediaQueue[i];
          final pending = queuedUploads[i];
          final message = await ChatService().sendMediaMessage(
            conversation: widget.conversation,
            filePath: item.path,
            isVideo: item.isVideo,
            videoAspectRatio: pending.aspectRatio,
            mediaBatchId: mediaBatchBaseId == null
                ? null
                : '$mediaBatchBaseId-${i ~/ 10}',
            text: i == 0 ? attachmentText : '',
            onPrepared: (totalBytes) {
              if (!mounted) return;
              setState(() {
                pending
                  ..prepared = true
                  ..totalBytes = totalBytes;
              });
            },
            onProgress: (sentBytes, totalBytes) {
              if (!mounted) return;
              setState(() {
                pending
                  ..prepared = true
                  ..sentBytes = sentBytes
                  ..totalBytes = totalBytes;
              });
            },
          );
          if (!mounted) return;
          setState(() => pendingMediaUploads.remove(pending));
          addMessageToLiveList(message, revealLatest: true);
        }
      } else {
        final message = await ChatService().sendFileMessage(
          conversation: widget.conversation,
          filePath: documentPath!,
          fileName: selectedFileName ?? documentPath.split('/').last,
          isMusic: selectedFileIsMusic,
          audioDuration: selectedFileAudioDuration,
          text: attachmentText,
        );
        if (!mounted) return;
        addMessageToLiveList(message, revealLatest: true);
      }

      textController.clear();
      setState(() {
        selectedMediaPath = null;
        selectedMediaIsVideo = false;
        selectedMediaItems = [];
        selectedFilePath = null;
        selectedFileName = null;
        selectedFileIsMusic = false;
        selectedFileAudioDuration = 0;
        replyTo = null;
        mentionQuery = null;
      });
    } catch (e) {
      debugPrint('SEND ATTACHMENT ERROR: $e');
      if (mounted) {
        setState(() {
          pendingMediaUploads.removeWhere(queuedUploads.contains);
        });
      }
    }

    setState(() {
      sending = false;
    });
  }

  Future<void> sendGif(GiphyGif gif) async {
    if (sending || gif.url.isEmpty) return;
    final selectedFromExpandedSearch = gifSearchExpanded;
    setState(() {
      sending = true;
      mentionQuery = null;
    });

    if (!await ensureInteractionAllowed()) {
      if (mounted) setState(() => sending = false);
      return;
    }

    if (selectedFromExpandedSearch && mounted) {
      FocusScope.of(context).unfocus();
      setState(() {
        gifSearchExpanded = false;
        gifSearchKeyboardVisible = false;
        showEmojiPicker = true;
        gifPickerStartsOnGif = true;
      });
    }

    try {
      final response = await http.get(Uri.parse(gif.url));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        throw Exception('GIF download failed (${response.statusCode})');
      }
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/giphy_${gif.id}.gif');
      await file.writeAsBytes(response.bodyBytes, flush: true);

      final selectedReply = replyTo;
      final message = await ChatService().sendGifMessage(
        conversation: widget.conversation,
        filePath: file.path,
        text: composeReplyText(selectedReply, textController.text.trim()),
      );
      if (!mounted) return;
      addMessageToLiveList(message, revealLatest: true);
      textController.clear();
      setState(() {
        replyTo = null;
        mentionQuery = null;
        // A GIF selected from full-screen search returns to the compact GIF
        // picker. A selection made in the compact picker keeps its old
        // behaviour and closes the picker after sending.
        showEmojiPicker = selectedFromExpandedSearch;
        gifSearchExpanded = false;
        gifPickerStartsOnGif = selectedFromExpandedSearch;
        gifSearchKeyboardVisible = false;
      });
    } catch (error) {
      debugPrint('GIF SEND ERROR: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не вдалося надіслати GIF')),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<double> readLocalVideoAspectRatio(String path) async {
    final controller = VideoPlayerController.file(File(path));
    try {
      await controller.initialize();
      final aspectRatio = controller.value.aspectRatio;
      return aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 1.5;
    } catch (_) {
      return 1.5;
    } finally {
      await controller.dispose();
    }
  }

  Future<void> startRecording() async {
    final hasPermission = await recorder.hasPermission();

    if (!hasPermission) return;

    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';

    await recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 32000,
        sampleRate: 24000,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ),
      path: path,
    );
    await setRecordingScreenAwake(true);

    setState(() {
      isRecording = true;
      recordedAudioPath = null;
      recordedDuration = 0;
      recordStartTime = DateTime.now();
    });

    recordingTimer?.cancel();
    recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !isRecording || recordStartTime == null) return;

      setState(() {
        recordedDuration = DateTime.now()
            .difference(recordStartTime!)
            .inSeconds;
      });
    });
  }

  Future<void> stopRecording() async {
    String? path;
    try {
      path = await recorder.stop();
    } finally {
      await setRecordingScreenAwake(false);
    }
    recordingTimer?.cancel();
    recordingTimer = null;

    final duration = recordStartTime == null
        ? 1
        : DateTime.now().difference(recordStartTime!).inSeconds;

    setState(() {
      isRecording = false;
      recordedAudioPath = path;
      recordedDuration = duration < 1 ? 1 : duration;
    });
  }

  Future<void> setRecordingScreenAwake(bool enabled) async {
    try {
      if (enabled) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (error) {
      debugPrint('RECORDING WAKELOCK ERROR: $error');
    }
  }

  void deleteRecordedAudio() {
    if (recordedAudioPath != null) {
      final path = recordedAudioPath!;
      unawaited(File(path).delete().catchError((_) => File(path)));
    }

    setState(() {
      recordedAudioPath = null;
      recordedDuration = 0;
    });
  }

  String formatRecordingDuration(int seconds) {
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;
    return '$minutes:${remainingSeconds.toString().padLeft(2, '0')}';
  }

  String formatFileSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }

  Future<void> openMessageFile(MessageModel message) async {
    final file = message.file;
    if (file == null) return;

    final uri = Uri.parse(ApiConfig.fileUrl(file));
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> openChatLink(String value) async {
    final normalized =
        value.startsWith('http://') || value.startsWith('https://')
        ? value
        : 'https://$value';
    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.hasScheme) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String forwardedMessageToastText() {
    switch (AppLanguageScope.of(context).code) {
      case 'uk':
        return '\u{041f}\u{043e}\u{0432}\u{0456}\u{0434}\u{043e}\u{043c}\u{043b}\u{0435}\u{043d}\u{043d}\u{044f} \u{043f}\u{0435}\u{0440}\u{0435}\u{0441}\u{043b}\u{0430}\u{043d}\u{043e}';
      case 'ru':
        return '\u{0421}\u{043e}\u{043e}\u{0431}\u{0449}\u{0435}\u{043d}\u{0438}\u{0435} \u{043f}\u{0435}\u{0440}\u{0435}\u{0441}\u{043b}\u{0430}\u{043d}\u{043e}';
      default:
        return 'Message forwarded';
    }
  }

  Future<void> sendRecordedAudio() async {
    if (recordedAudioPath == null || sending) return;
    final selectedReply = replyTo;
    setState(() {
      sending = true;
      mentionQuery = null;
    });
    if (!await ensureInteractionAllowed()) {
      if (mounted) {
        setState(() {
          sending = false;
        });
      }
      return;
    }

    try {
      final message = await ChatService().sendAudioMessage(
        conversation: widget.conversation,
        filePath: recordedAudioPath!,
        duration: recordedDuration,
        text: composeReplyText(selectedReply, ''),
      );

      deleteRecordedAudio();
      if (mounted) {
        setState(() {
          replyTo = null;
        });
      }
      addMessageToLiveList(message, revealLatest: true);
    } catch (e) {
      debugPrint('SEND AUDIO ERROR: $e');
    }

    setState(() {
      sending = false;
    });
  }

  Future<void> deleteMessage(MessageModel message) async {
    try {
      await ChatService().deleteMessage(message.id);
      removeMessageFromLiveList(message.id);
    } catch (e) {
      debugPrint('DELETE MESSAGE ERROR: $e');
    }
  }

  Future<void> sendForwardMessage(ConversationModel conversation) async {
    if (forwardMessageData == null) return;

    try {
      await ChatService().forwardMessage(
        conversation: conversation,
        message: forwardMessageData!,
      );

      setState(() {
        forwardMessageData = null;
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(forwardedMessageToastText())));
    } catch (e) {
      debugPrint('FORWARD ERROR: $e');
    }
  }

  String readReceiptTimestamp(DateTime value) {
    final local = value.toLocal();
    final date =
        '${local.day.toString().padLeft(2, '0')}.${local.month.toString().padLeft(2, '0')}';
    final time =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    return switch (AppLanguage.instance.code) {
      'uk' => '$date о $time',
      'ru' => '$date в $time',
      _ => '$date at $time',
    };
  }

  String readReceiptsLabel(int count) {
    if (!widget.conversation.isGroup) {
      return switch (AppLanguage.instance.code) {
        'uk' => 'Прочитано',
        'ru' => 'Прочитано',
        _ => 'Read',
      };
    }
    return switch (AppLanguage.instance.code) {
      'uk' => 'Переглянули: $count',
      'ru' => 'Просмотрели: $count',
      _ => 'Seen by $count',
    };
  }

  String receiptViewedTimestamp(DateTime? value) {
    final label = widget.conversation.isGroup
        ? switch (AppLanguage.instance.code) {
            'uk' => 'Переглянуто',
            'ru' => 'Просмотрено',
            _ => 'Seen',
          }
        : readReceiptsLabel(1);
    return value == null ? label : '$label ${readReceiptTimestamp(value)}';
  }

  String receiptName(Map<String, dynamic> receipt) =>
      (receipt['display_name'] ?? receipt['username'] ?? 'User').toString();

  String receiptInitial(Map<String, dynamic> receipt) {
    final name = receiptName(receipt).trim();
    return name.isEmpty ? '?' : name[0].toUpperCase();
  }

  String receiptIdentity(Map<String, dynamic> receipt) {
    final username = receipt['username']?.toString() ?? '';
    if (username.isNotEmpty) return username;
    final userId =
        receipt['user_id']?.toString() ?? receipt['id']?.toString() ?? '';
    return userId.isNotEmpty ? userId : receiptName(receipt);
  }

  Widget buildReadReceiptsMenuItem(List<Map<String, dynamic>> receipts) {
    final colors = Theme.of(context).colorScheme;
    final firstReadAt = DateTime.tryParse(
      receipts.first['last_read_at']?.toString() ?? '',
    );
    final preview = receipts.take(3).toList();

    return Row(
      children: [
        Icon(Icons.done_all, color: colors.onSurfaceVariant),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            widget.conversation.isGroup
                ? readReceiptsLabel(receipts.length)
                : '${readReceiptsLabel(1)}${firstReadAt == null ? '' : ' ${readReceiptTimestamp(firstReadAt)}'}',
            style: TextStyle(color: colors.onSurface),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (widget.conversation.isGroup)
          SizedBox(
            width: 58,
            height: 28,
            child: Stack(
              children: [
                for (var index = 0; index < preview.length; index++)
                  Positioned(
                    left: index * 16.0,
                    child: CircleAvatar(
                      radius: 13,
                      backgroundColor: IdentityColors.avatarBackground(
                        receiptIdentity(preview[index]),
                      ),
                      foregroundColor: IdentityColors.avatarForeground,
                      backgroundImage: cachedImageProvider(
                        ApiConfig.fileUrl(preview[index]['avatar']?.toString()),
                      ),
                      child:
                          preview[index]['avatar']?.toString().isNotEmpty ==
                              true
                          ? null
                          : Text(
                              receiptInitial(preview[index]),
                              style: TextStyle(
                                fontSize: 11,
                                color: IdentityColors.avatarForeground,
                              ),
                            ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> openReceiptPrivateChat(Map<String, dynamic> receipt) async {
    final username = receipt['username']?.toString();
    if (username == null || username.isEmpty) return;

    try {
      final profile = await ProfileService().getUserProfile(username);
      if (!mounted || profile.id <= 0 || profile.id == currentUserId) return;
      final createdConversation = await ChatService().createConversation(
        profile.id,
      );
      if (!mounted) return;
      final conversation = ConversationModel(
        id: createdConversation.id,
        userId: profile.id,
        displayName: profile.displayName ?? profile.username,
        username: profile.username,
        avatar: profile.avatar,
        unreadCount: 0,
      );
      await Navigator.of(
        context,
      ).push(ChatScreen.route(conversation: conversation));
    } catch (error) {
      debugPrint('OPEN READ RECEIPT PRIVATE CHAT ERROR: $error');
    }
  }

  Future<void> showReadReceiptsSheet(
    List<Map<String, dynamic>> receipts,
  ) async {
    final colors = Theme.of(context).colorScheme;
    final title = widget.conversation.isGroup
        ? switch (AppLanguage.instance.code) {
            'uk' => 'Переглянули: ${receipts.length}',
            'ru' => 'Просмотрели: ${receipts.length}',
            _ => 'Seen by ${receipts.length}',
          }
        : readReceiptsLabel(1);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: receipts.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    color: colors.outlineVariant.withValues(alpha: .5),
                  ),
                  itemBuilder: (_, index) {
                    final receipt = receipts[index];
                    final name = receiptName(receipt);
                    final readAt = DateTime.tryParse(
                      receipt['last_read_at']?.toString() ?? '',
                    );
                    final avatarUrl = ApiConfig.fileUrl(
                      receipt['avatar']?.toString(),
                    );
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        await openReceiptPrivateChat(receipt);
                      },
                      leading: CircleAvatar(
                        backgroundColor: IdentityColors.avatarBackground(
                          receiptIdentity(receipt),
                        ),
                        foregroundColor: IdentityColors.avatarForeground,
                        backgroundImage: cachedImageProvider(avatarUrl),
                        child: avatarUrl.isEmpty
                            ? Text(receiptInitial(receipt))
                            : null,
                      ),
                      title: Text(
                        name,
                        style: TextStyle(color: colors.onSurface),
                      ),
                      subtitle: Text(
                        receiptViewedTimestamp(readAt),
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                      trailing: Icon(
                        Icons.chevron_right,
                        color: colors.onSurfaceVariant,
                      ),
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

  void showMessageOptionsAt(
    Offset position,
    MessageModel message,
    bool isMine,
  ) async {
    FocusScope.of(context).unfocus();
    if (showEmojiPicker) {
      setState(() {
        showEmojiPicker = false;
      });
    }

    const popupWidth = 272.0;
    final screenSize = MediaQuery.sizeOf(context);
    final maxLeft = screenSize.width - popupWidth - 8;
    final popupLeft = (position.dx - popupWidth + 48)
        .clamp(8.0, maxLeft > 8 ? maxLeft : 8.0)
        .toDouble();
    final popupTop = (position.dy - 64)
        .clamp(8.0, screenSize.height - 320)
        .toDouble();

    final attachmentUrl = messageAttachmentUrl(message);
    var readReceipts = <Map<String, dynamic>>[];
    if (isMine) {
      try {
        readReceipts = await ChatService().getMessageReadReceipts(message.id);
      } catch (error) {
        debugPrint('LOAD MESSAGE READ RECEIPTS ERROR: $error');
      }
    }
    final selected = await runWithoutKeyboardRestore<String>(
      () => showMenu<String>(
        context: context,
        position: RelativeRect.fromRect(
          Rect.fromLTWH(popupLeft, popupTop, popupWidth, 1),
          Offset.zero & screenSize,
        ),
        constraints: const BoxConstraints.tightFor(width: popupWidth),
        color: Theme.of(context).colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        items: [
          PopupMenuItem(
            height: 48,
            padding: EdgeInsets.zero,
            child: Builder(
              builder: (menuContext) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children:
                      quickReactions.map((reaction) {
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            Navigator.of(menuContext).pop('reaction:$reaction');
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            child: Text(
                              reaction,
                              style: const TextStyle(fontSize: 23),
                            ),
                          ),
                        );
                      }).toList()..add(
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            Navigator.of(menuContext).pop('reaction_picker');
                          },
                          child: const SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(Icons.keyboard_arrow_down, size: 28),
                          ),
                        ),
                      ),
                );
              },
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'reply',
            child: Row(
              children: [
                const Icon(Icons.reply),
                const SizedBox(width: 12),
                Text(context.tr('reply')),
              ],
            ),
          ),
          if (message.text.isNotEmpty)
            PopupMenuItem(
              value: 'copy',
              child: Row(
                children: [
                  const Icon(Icons.copy),
                  const SizedBox(width: 12),
                  Text(context.tr('copy_text')),
                ],
              ),
            ),
          if (message.reactions.isNotEmpty)
            PopupMenuItem(
              value: 'reactions',
              child: Row(
                children: [
                  const Icon(Icons.sentiment_satisfied_alt_outlined),
                  const SizedBox(width: 12),
                  Text(switch (AppLanguage.instance.code) {
                    'uk' => 'Реакції',
                    'ru' => 'Реакции',
                    _ => 'Reactions',
                  }),
                ],
              ),
            ),
          PopupMenuItem(
            value: 'forward',
            child: Row(
              children: [
                const Icon(Icons.send),
                const SizedBox(width: 12),
                Text(context.tr('forward')),
              ],
            ),
          ),
          if (attachmentUrl != null)
            PopupMenuItem(
              value: 'download',
              child: Row(
                children: [
                  const Icon(Icons.download),
                  const SizedBox(width: 12),
                  Text(context.tr('download')),
                ],
              ),
            ),
          if (attachmentUrl != null)
            PopupMenuItem(
              value: 'share',
              child: Row(
                children: [
                  const Icon(Icons.share),
                  const SizedBox(width: 12),
                  Text(context.tr('share')),
                ],
              ),
            ),
          if (isMine && message.text.isNotEmpty)
            PopupMenuItem(
              value: 'edit',
              child: Row(
                children: [
                  const Icon(Icons.edit),
                  const SizedBox(width: 12),
                  Text(context.tr('edit')),
                ],
              ),
            ),
          if (!isMine)
            PopupMenuItem(
              value: 'report',
              child: Row(
                children: [
                  const Icon(Icons.flag_outlined),
                  const SizedBox(width: 12),
                  Text(switch (AppLanguage.instance.code) {
                    'uk' => 'Поскаржитися',
                    'ru' => 'Пожаловаться',
                    _ => 'Report',
                  }),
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
          if (isMine && readReceipts.isNotEmpty) ...[
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'read_receipts',
              child: buildReadReceiptsMenuItem(readReceipts),
            ),
          ],
        ],
      ),
    );

    if (selected == null) return;

    if (selected == 'reaction_picker') {
      final reaction = await showReactionPicker();
      if (reaction != null) {
        setMessageReaction(message, reaction);
      }
      return;
    }

    if (selected.startsWith('reaction:')) {
      setMessageReaction(message, selected.replaceFirst('reaction:', ''));
      return;
    }

    if (selected == 'reactions') {
      await showMessageReactionsSheet(message);
      return;
    }

    if (selected == 'read_receipts') {
      await showReadReceiptsSheet(readReceipts);
      return;
    }

    if (selected == 'copy') {
      Clipboard.setData(ClipboardData(text: message.text));
    }

    if (selected == 'reply') {
      beginReply(message);
    }

    if (selected == 'edit') {
      setState(() {
        editingMessage = message;
        replyTo = null;
        textController.text = message.text;
      });
      textFocusNode.requestFocus();
    }

    if (selected == 'delete') {
      await deleteMessage(message);
    }

    if (selected == 'forward') {
      setState(() {
        forwardMessageData = message;
      });
    }

    if (selected == 'download' && attachmentUrl != null) {
      NativeFileActions.downloadUrl(attachmentUrl, name: message.fileName);
    }

    if (selected == 'share' && attachmentUrl != null) {
      NativeFileActions.shareText(attachmentUrl);
    }

    if (selected == 'report') {
      await showReportContentSheet(
        context,
        entityType: 'message',
        entityId: message.id,
        reportedUserId: message.senderId,
      );
    }
  }

  String? messageAttachmentUrl(MessageModel message) {
    final path =
        message.image ?? message.video ?? message.audio ?? message.file;
    if (path == null || path.isEmpty) return null;
    return ApiConfig.fileUrl(path);
  }

  Widget buildAttachmentMenuButton(MessageModel message, bool isMine) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = isDark
        ? Colors.white.withValues(alpha: 0.82)
        : const Color(0xff374151);

    return InkResponse(
      radius: 14,
      onTapDown: (details) {
        showMessageOptionsAt(details.globalPosition, message, isMine);
      },
      child: SizedBox(
        width: 22,
        height: 24,
        child: Icon(Icons.more_vert, size: 22, color: color),
      ),
    );
  }

  Widget buildVisualMediaMenuButton(MessageModel message, bool isMine) {
    return Material(
      color: Colors.black.withValues(alpha: 0.42),
      shape: const CircleBorder(),
      child: InkResponse(
        radius: 20,
        onTapDown: (details) {
          showMessageOptionsAt(details.globalPosition, message, isMine);
        },
        child: const SizedBox(
          width: 34,
          height: 34,
          child: Icon(Icons.more_vert, size: 24, color: Colors.white),
        ),
      ),
    );
  }

  Widget withAttachmentMenu({
    required Widget child,
    required MessageModel message,
    required bool isMine,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: 0,
          right: -6,
          child: buildAttachmentMenuButton(message, isMine),
        ),
      ],
    );
  }

  Future<String?> showReactionPicker() {
    return runWithoutKeyboardRestore<String>(
      () => showModalBottomSheet<String>(
        context: context,
        backgroundColor: Theme.of(context).colorScheme.surface,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (context) {
          return SafeArea(
            top: false,
            child: SimpleEmojiPicker(
              height: 360,
              onEmojiSelected: (emoji) => Navigator.of(context).pop(emoji),
            ),
          );
        },
      ),
    );
  }

  Future<void> showMessageReactionsSheet(MessageModel message) {
    final entries = message.reactions
        .expand(
          (reaction) => reaction.users.map(
            (user) => (reaction: reaction.reaction, user: user),
          ),
        )
        .toList();
    final title = switch (AppLanguage.instance.code) {
      'uk' => 'Реакції',
      'ru' => 'Реакции',
      _ => 'Reactions',
    };
    final emptyTitle = switch (AppLanguage.instance.code) {
      'uk' => 'Ще немає реакцій',
      'ru' => 'Пока нет реакций',
      _ => 'No reactions yet',
    };

    return runWithoutKeyboardRestore<void>(
      () => showModalBottomSheet<void>(
        context: context,
        backgroundColor: Theme.of(context).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetContext) {
          final colors = Theme.of(sheetContext).colorScheme;
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.outlineVariant,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  if (entries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 26),
                      child: Text(emptyTitle),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: entries.length,
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, color: colors.outlineVariant),
                        itemBuilder: (_, index) {
                          final entry = entries[index];
                          final user = entry.user;
                          final name =
                              user.displayName ?? user.username ?? 'User';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: IdentityColors.avatarBackground(
                                user.username ?? name,
                              ),
                              backgroundImage: cachedImageProvider(
                                user.avatar == null
                                    ? null
                                    : ApiConfig.fileUrl(user.avatar),
                              ),
                              child: user.avatar == null
                                  ? Text(
                                      name[0].toUpperCase(),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    )
                                  : null,
                            ),
                            title: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: user.username == null
                                ? null
                                : Text('@${user.username}'),
                            trailing: Text(
                              entry.reaction,
                              style: const TextStyle(fontSize: 26),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void setMessageReaction(MessageModel message, String reaction) {
    final currentReaction = myReactionFor(message);
    final nextReaction = currentReaction == reaction ? null : reaction;

    socket.emitWithAck(
      'messageReaction',
      {
        'conversationId': widget.conversation.id,
        'messageId': message.id,
        'reaction': nextReaction,
      },
      (data) {
        if (!mounted || data is! Map || data['ok'] != true) return;
        handleMessageReactionUpdated(data);
      },
    );
  }

  String composeReplyText(MessageModel? source, String text) {
    if (source == null) return text;

    final preview = messagePreview(source);
    final name = messageAuthor(source);
    final shortPreview = preview.length > 80
        ? preview.substring(0, 80)
        : preview;
    final replyTimestamp = source.createdAt.toUtc().millisecondsSinceEpoch;
    return 'Reply to $name: $shortPreview [[reply:${source.id}:$replyTimestamp]]\n$text';
  }

  Future<void> sendMessage() async {
    final text = textController.text.trim();
    if (text.isEmpty || sending) return;
    setState(() {
      sending = true;
      mentionQuery = null;
    });

    if (editingMessage != null) {
      try {
        if (!await ensureInteractionAllowed()) {
          if (mounted) {
            setState(() {
              sending = false;
            });
          }
          return;
        }

        final updatedText = await ChatService().updateMessage(
          messageId: editingMessage!.id,
          text: text,
        );

        textController.clear();

        setState(() {
          final editedId = editingMessage!.id;
          liveMessages = (liveMessages ?? <MessageModel>[]).map((message) {
            return message.id == editedId
                ? message.copyWith(text: updatedText)
                : message;
          }).toList();
          editingMessage = null;
          sending = false;
          mentionQuery = null;
        });
      } catch (e) {
        debugPrint('EDIT MESSAGE ERROR: $e');

        setState(() {
          sending = false;
        });
      }

      return;
    }

    final finalText = composeReplyText(replyTo, text);

    final now = DateTime.now();
    final clientMessageId =
        '${currentUserId ?? 0}-${now.microsecondsSinceEpoch}';
    final optimisticMessage = MessageModel(
      id: -now.microsecondsSinceEpoch,
      senderId: currentUserId ?? 0,
      text: finalText,
      status: 'sending',
      createdAt: now,
      clientMessageId: clientMessageId,
      username: currentUsername,
      displayName: currentUsername,
      audioDuration: 0,
    );

    addMessageToLiveList(
      optimisticMessage,
      // A normally opened chat already contains the newest page, so the
      // optimistic message can be revealed immediately. A chat opened around
      // an older target waits for the confirmed send before loading the latest
      // page, otherwise that reload could temporarily remove the optimistic
      // item.
      revealLatest: !hasNewerMessages,
    );
    textController.clear();
    setState(() {
      replyTo = null;
      mentionQuery = null;
    });

    try {
      final sentMessage = await ChatService().sendTextMessage(
        conversation: widget.conversation,
        text: finalText,
        clientMessageId: clientMessageId,
      );
      addMessageToLiveList(sentMessage, revealLatest: true);
    } catch (e) {
      debugPrint('SEND TEXT ERROR: $e');
      removeMessageFromLiveList(optimisticMessage.id);

      final interactionAllowed = await ensureInteractionAllowed();
      if (interactionAllowed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('message_send_failed'))),
        );
      }
    }

    if (mounted) {
      setState(() {
        sending = false;
      });
    }
  }

  String messageTime(MessageModel message) {
    final local = message.createdAt.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  bool sameMessageDay(DateTime a, DateTime b) {
    final first = a.toLocal();
    final second = b.toLocal();
    return first.year == second.year &&
        first.month == second.month &&
        first.day == second.day;
  }

  String localizedChatMonth(int month) {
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
        'січ',
        'лют',
        'бер',
        'квіт',
        'трав',
        'черв',
        'лип',
        'серп',
        'вер',
        'жовт',
        'лист',
        'груд',
      ],
      'ru': [
        'янв',
        'фев',
        'мар',
        'апр',
        'май',
        'июн',
        'июл',
        'авг',
        'сен',
        'окт',
        'ноя',
        'дек',
      ],
    };

    return values[language]?[month - 1] ?? values['en']![month - 1];
  }

  String formatMessageDateLabel(DateTime value) {
    final local = value.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final messageDay = DateTime(local.year, local.month, local.day);
    final diff = today.difference(messageDay).inDays;

    if (diff == 0) return context.tr('today');
    if (diff == 1) return context.tr('yesterday');

    final month = localizedChatMonth(local.month);
    if (local.year == now.year) {
      return '${local.day} $month';
    }

    return '${local.day} $month ${local.year}';
  }

  Widget buildDateSeparator(DateTime date) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xff242424) : Colors.white,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          formatMessageDateLabel(date),
          style: TextStyle(
            color: isDark ? const Color(0xfff8fafc) : const Color(0xff111827),
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  String unreadMessagesLabel() {
    return switch (AppLanguageScope.of(context).code) {
      'uk' => 'Непрочитані повідомлення',
      'ru' => 'Непрочитанные сообщения',
      _ => 'Unread messages',
    };
  }

  Widget buildUnreadMessagesMarker() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xff242424) : Colors.white,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          unreadMessagesLabel(),
          style: TextStyle(
            color: isDark ? const Color(0xfff8fafc) : const Color(0xff111827),
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget buildFloatingDateBadge() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Positioned(
      top: 10,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: showFloatingDate ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: AnimatedSlide(
            offset: showFloatingDate ? Offset.zero : const Offset(0, -0.25),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xff242424) : Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Text(
                  floatingDateText,
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xff111827),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildScrollDownButton(double bottomOffset) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Positioned(
      right: 14,
      bottom: bottomOffset,
      child: AnimatedSlide(
        offset: showScrollDownButton ? Offset.zero : const Offset(0, 0.22),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: showScrollDownButton ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: IgnorePointer(
            ignoring: !showScrollDownButton,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Material(
                  color: isDark
                      ? const Color(0xff1f1f1f)
                      : Colors.white.withValues(alpha: 0.96),
                  shape: const CircleBorder(),
                  elevation: 6,
                  shadowColor: Colors.black.withValues(
                    alpha: isDark ? 0.45 : 0.18,
                  ),
                  child: InkResponse(
                    onTap: scrollToLatestMessage,
                    customBorder: const CircleBorder(),
                    child: SizedBox(
                      width: 54,
                      height: 54,
                      child: Center(
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 34,
                          color: isDark ? Colors.white : colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
                if (unreadMessagesRemaining > 0)
                  Positioned(
                    top: -31,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 24),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark
                                ? const Color(0xff1f1f1f)
                                : Colors.white,
                            width: 2,
                          ),
                        ),
                        child: Text(
                          '$unreadMessagesRemaining',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget messageStatusIcon(MessageModel message) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (message.status == 'sending') {
      return SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(
          strokeWidth: 1.5,
          color: isDark ? Colors.white70 : Colors.black54,
        ),
      );
    }

    return Icon(
      message.status == 'read'
          ? Icons.done_all
          : message.status == 'delivered'
          ? Icons.done_all
          : Icons.check,
      size: 14,
      color: message.status == 'read'
          ? AppColors.readReceipt
          : isDark
          ? Colors.white70
          : Colors.black54,
    );
  }

  Widget buildMessageMeta(MessageModel message, bool isMine) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          messageTime(message),
          style: TextStyle(
            color: isDark ? Colors.white70 : Colors.black54,
            fontSize: 11,
          ),
        ),
        if (isMine) ...[const SizedBox(width: 3), messageStatusIcon(message)],
      ],
    );
  }

  Widget buildMediaMessageMeta(MessageModel message, bool isMine) {
    final statusIcon = message.status == 'read' || message.status == 'delivered'
        ? Icons.done_all
        : Icons.check;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            messageTime(message),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (isMine) ...[
            const SizedBox(width: 3),
            Icon(statusIcon, size: 14, color: Colors.white),
          ],
        ],
      ),
    );
  }

  List<InlineSpan> buildMessageMetaSpans(MessageModel message, bool isMine) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return [
      const TextSpan(text: '  '),
      TextSpan(
        text: messageTime(message),
        style: TextStyle(
          color: isDark ? Colors.white70 : Colors.black54,
          fontSize: 12,
          fontWeight: FontWeight.w400,
        ),
      ),
      if (isMine)
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(left: 3),
            child: messageStatusIcon(message),
          ),
        ),
    ];
  }

  Map<String, String>? parseReplyMessage(String text) {
    final reply = parseReplyMessageEnvelope(text);
    if (reply == null) return null;

    return {
      'name': reply.name,
      'preview': visibleReplyPreview(reply.preview),
      'text': visibleMessageBody(reply.body),
      if (reply.messageId != null) 'messageId': reply.messageId!,
      if (reply.createdAtMs != null) 'createdAtMs': reply.createdAtMs!,
    };
  }

  ({String type, String path})? compactPreviewForMessage(MessageModel message) {
    final image = message.image;
    if (image != null && image.isNotEmpty) {
      return (type: isGifPath(image) ? 'gif' : 'image', path: image);
    }
    final video = message.video;
    if (video != null && video.isNotEmpty) {
      return (type: 'video', path: video);
    }
    return null;
  }

  ({String type, String path})? replyMediaPreview(Map<String, String> reply) {
    final messageId = int.tryParse(reply['messageId'] ?? '');
    if (messageId == null) return null;
    for (final message in liveMessages ?? const <MessageModel>[]) {
      if (message.id == messageId) {
        return compactPreviewForMessage(message);
      }
    }
    return null;
  }

  Map<String, String>? parseForwardMessage(String text) {
    if (!text.startsWith('FORWARDED|')) return null;

    final parts = text.split('|');

    if (parts.length < 3) return null;

    return {'name': parts[1], 'text': parts.sublist(2).join('|')};
  }

  Widget buildReplyBox(
    Map<String, String> reply, {
    required MessageModel sourceMessage,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    final messageId = int.tryParse(reply['messageId'] ?? '');
    final mediaPreview = replyMediaPreview(reply);
    final canRevealTarget =
        messageId != null || (reply['preview'] ?? '').trim().length >= 2;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: canRevealTarget
          ? () => revealReplyTarget(reply, sourceMessage: sourceMessage)
          : null,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 7),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xff172033) : const Color(0xffdbeafe),
          borderRadius: BorderRadius.circular(10),
          border: Border(
            left: BorderSide(
              color: isDark ? const Color(0xff60a5fa) : const Color(0xff0ed471),
              width: 4,
            ),
          ),
        ),
        child: Row(
          children: [
            if (mediaPreview != null) ...[
              CompactMediaPreview(
                type: mediaPreview.type,
                mediaUrl: ApiConfig.fileUrl(mediaPreview.path),
                width: 42,
                height: 42,
                borderRadius: BorderRadius.circular(7),
              ),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr(
                      'replying_to',
                      values: {'name': reply['name'] ?? 'User'},
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isDark
                          ? const Color(0xff93c5fd)
                          : AppColors.primary,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    reply['preview'] ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isDark
                          ? colors.onSurface.withValues(alpha: 0.78)
                          : const Color(0xff374151),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildForwardBox(Map<String, String> forward) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: isDark
            ? colors.surfaceContainerHighest
            : const Color(0xfffff7ed),
        borderRadius: BorderRadius.circular(10),
      ),
      child: RichText(
        text: TextSpan(
          style: TextStyle(
            color: isDark
                ? colors.onSurface.withValues(alpha: 0.78)
                : const Color(0xff9a3412),
            fontSize: 12,
          ),
          children: [
            TextSpan(text: '${context.tr('forwarded_from')} '),
            TextSpan(
              text: forward['name'] ?? 'User',
              style: TextStyle(
                color: isDark ? colors.primary : const Color(0xffea580c),
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> revealReplyTarget(
    Map<String, String> reply, {
    required MessageModel sourceMessage,
    bool allowSourceTarget = false,
  }) async {
    var messageId = int.tryParse(reply['messageId'] ?? '');
    var createdAtMs = int.tryParse(reply['createdAtMs'] ?? '');

    if (!allowSourceTarget && messageId == sourceMessage.id) {
      messageId = null;
      createdAtMs = null;
    }

    if (messageId == null) {
      final preview = (reply['preview'] ?? '').trim();
      if (preview.length < 2) return;

      bool sameAuthor(String candidate) {
        final expected = (reply['name'] ?? '').trim().toLowerCase();
        return expected.isEmpty || candidate.trim().toLowerCase() == expected;
      }

      final loadedCandidates =
          (liveMessages ?? const <MessageModel>[])
              .where(
                (message) =>
                    message.id != sourceMessage.id &&
                    !message.createdAt.isAfter(sourceMessage.createdAt) &&
                    sameAuthor(messageAuthor(message)) &&
                    messagePreview(message).contains(preview),
              )
              .toList()
            ..sort((left, right) {
              final leftExact = messagePreview(left).trim() == preview;
              final rightExact = messagePreview(right).trim() == preview;
              if (leftExact != rightExact) return leftExact ? -1 : 1;
              return right.createdAt.compareTo(left.createdAt);
            });

      if (loadedCandidates.isNotEmpty) {
        final target = loadedCandidates.first;
        messageId = target.id;
        createdAtMs = target.createdAt.toUtc().millisecondsSinceEpoch;
      }

      try {
        if (messageId == null) {
          final results = await ChatService().searchMessages(
            query: preview,
            limit: 50,
          );
          final matching =
              results.where((result) {
                if (result.messageId == sourceMessage.id ||
                    result.conversationId != widget.conversation.id ||
                    result.createdAt.isAfter(sourceMessage.createdAt)) {
                  return false;
                }
                final author = (result.senderName ?? '').trim();
                return (author.isEmpty || sameAuthor(author)) &&
                    result.text.contains(preview);
              }).toList()..sort((left, right) {
                final leftExact = left.text.trim() == preview;
                final rightExact = right.text.trim() == preview;
                if (leftExact != rightExact) return leftExact ? -1 : 1;
                return right.createdAt.compareTo(left.createdAt);
              });
          if (matching.isEmpty) return;

          final target = matching.first;
          messageId = target.messageId;
          createdAtMs = target.createdAt.toUtc().millisecondsSinceEpoch;
        }
      } catch (error) {
        debugPrint('FIND LEGACY REPLY TARGET ERROR: $error');
        return;
      }
    }

    final targetMessageId = messageId;

    messageHighlightTimer?.cancel();
    if (mounted) {
      setState(() => highlightedMessageId = targetMessageId);
    }

    final alreadyLoaded = (liveMessages ?? const <MessageModel>[]).any(
      (message) => message.id == targetMessageId,
    );

    if (!alreadyLoaded && createdAtMs != null) {
      final createdAt = DateTime.fromMillisecondsSinceEpoch(
        createdAtMs,
        isUtc: true,
      ).toLocal();

      try {
        final pages = await Future.wait([
          ChatService().getMessages(
            widget.conversation.id,
            before: createdAt.add(const Duration(milliseconds: 1)),
            limit: messagePageSize,
          ),
          ChatService().getMessages(
            widget.conversation.id,
            after: createdAt,
            limit: messagePageSize,
          ),
        ]);
        if (!mounted) return;

        final ids = <int>{};
        final messages = [
          ...pages[0],
          ...pages[1],
        ].where((message) => ids.add(message.id)).toList();

        setState(() {
          liveMessages = messages;
          hasMoreMessages = pages[0].length == messagePageSize;
          hasNewerMessages = pages[1].length == messagePageSize;
          highlightedMessageId = targetMessageId;
        });
      } catch (error) {
        debugPrint('REVEAL REPLY TARGET ERROR: $error');
        if (!mounted) return;
      }
    }

    await WidgetsBinding.instance.endOfFrame;
    var targetContext = targetMessageKey.currentContext;

    // ListView builds only visible children. Move close to an off-screen
    // reply target first, then ensureVisible can scroll to its exact position.
    if (targetContext == null && scrollController.hasClients) {
      final messages = liveMessages ?? const <MessageModel>[];
      final targetIndex = messages.indexWhere(
        (message) => message.id == targetMessageId,
      );
      if (targetIndex >= 0 && messages.length > 1) {
        final reversedIndex = messages.length - 1 - targetIndex;
        final estimatedOffset =
            scrollController.position.maxScrollExtent *
            reversedIndex /
            (messages.length - 1);
        scrollController.jumpTo(estimatedOffset);
        await WidgetsBinding.instance.endOfFrame;
        targetContext = targetMessageKey.currentContext;
      }
    }

    if (targetContext != null) {
      await Scrollable.ensureVisible(
        targetContext,
        alignment: 0.5,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }

    messageHighlightTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted || highlightedMessageId != targetMessageId) return;
      setState(() => highlightedMessageId = null);
    });
  }

  int standaloneEmojiCount(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 0;

    var count = 0;
    for (final rune in trimmed.runes) {
      if (rune == 0x20 || // space
          rune == 0x0A || // line feed
          rune == 0x0D || // carriage return
          rune == 0x200D || // zero-width joiner
          rune == 0xFE0F || // emoji variation selector
          rune == 0x20E3 || // keycap combiner
          (rune >= 0x1F3FB && rune <= 0x1F3FF)) {
        continue;
      }
      final isEmoji =
          (rune >= 0x1F000 && rune <= 0x1FAFF) ||
          (rune >= 0x2600 && rune <= 0x27BF) ||
          rune == 0x00A9 ||
          rune == 0x00AE ||
          rune == 0x203C ||
          rune == 0x2049 ||
          rune == 0x2122 ||
          rune == 0x2139 ||
          rune == 0x3030 ||
          rune == 0x303D ||
          rune == 0x3297 ||
          rune == 0x3299;
      if (!isEmoji) return 0;
      count++;
    }
    return count;
  }

  List<InlineSpan> buildLinkifiedTextSpans(String text, TextStyle style) {
    final tokenPattern = RegExp(
      r'((?:https?://|www\.)[^\s<]+|\b(?:[a-z0-9-]+\.)+(?:com|org|net|ua|io|app|dev|info|me|co)(?:/[^\s<]*)?|@[a-zA-Z0-9_]+(?:\s\u200B[a-zA-Z0-9_]+)*)',
      caseSensitive: false,
    );
    final spans = <InlineSpan>[];
    var start = 0;

    for (final match in tokenPattern.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }

      final token = match.group(0)!;
      final mention = RegExp(
        r'^@([a-zA-Z0-9_]+(?:\s\u200B[a-zA-Z0-9_]+)*)$',
      ).firstMatch(token);
      if (mention != null) {
        final username = mention.group(1)!.replaceAll('\u200B', '');
        if (username.toLowerCase() == 'all') {
          spans.add(TextSpan(text: token));
        } else {
          spans.add(
            TextSpan(
              text: token.replaceAll('\u200B', ''),
              style: style.copyWith(
                color: _mentionColor,
                fontWeight: FontWeight.w500,
                decoration: TextDecoration.underline,
                decorationColor: _mentionColor,
              ),
              recognizer: TapGestureRecognizer()
                ..onTap = () => openMentionPrivateChat(username),
            ),
          );
        }
        start = match.end;
        continue;
      }

      final url = token;
      spans.add(
        TextSpan(
          text: url,
          style: style.copyWith(
            color: Theme.of(context).colorScheme.primary,
            decoration: TextDecoration.underline,
            decorationColor: Theme.of(context).colorScheme.primary,
          ),
          recognizer: TapGestureRecognizer()..onTap = () => openChatLink(url),
        ),
      );
      start = match.end;
    }

    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return spans.isEmpty ? [TextSpan(text: text)] : spans;
  }

  Widget buildTextWithMeta(String text, MessageModel message, bool isMine) {
    final emojiCount = standaloneEmojiCount(text);
    if (emojiCount > 0) {
      final emojiStyle = TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: emojiCount == 1 ? 88 : 44,
        height: 1.1,
      );

      return Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Text(text.trim(), style: emojiStyle),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: buildMessageMeta(message, isMine),
          ),
        ],
      );
    }

    final textStyle = TextStyle(
      color: Theme.of(context).colorScheme.onSurface,
      fontSize: 16,
      fontWeight: FontWeight.w400,
      height: 1.35,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(style: textStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        );

        final metaPainter = TextPainter(
          text: TextSpan(
            text: '${messageTime(message)}${isMine ? '  вњ“вњ“' : ''}',
            style: const TextStyle(fontSize: 12),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        painter.text = TextSpan(text: text, style: textStyle);
        painter.layout(maxWidth: constraints.maxWidth);

        final isSingleLine = !painter.didExceedMaxLines;

        if (isSingleLine &&
            painter.width + metaPainter.width + 14 <= constraints.maxWidth) {
          return RichText(
            text: TextSpan(
              style: textStyle,
              children: [
                ...buildLinkifiedTextSpans(text, textStyle),
                ...buildMessageMetaSpans(message, isMine),
              ],
            ),
          );
        }

        return Stack(
          children: [
            SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 17),
                child: RichText(
                  text: TextSpan(
                    style: textStyle,
                    children: buildLinkifiedTextSpans(text, textStyle),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: buildMessageMeta(message, isMine),
            ),
          ],
        );
      },
    );
  }

  Widget buildMessageContent(MessageModel message, bool isMine) {
    final reply = parseReplyMessage(message.text);
    final forward = parseForwardMessage(message.text);
    final hasVisualMedia = message.image != null || message.video != null;
    final isGif = isGifMessage(message);
    final screenSize = MediaQuery.sizeOf(context);
    final imageMaxWidth = screenSize.width * 0.8;
    final imageMaxHeight = screenSize.height * 0.5;
    final videoMaxWidth = screenSize.width * 0.8;
    final videoMaxHeight = screenSize.height * 0.5;
    final visibleText = forward != null
        ? forward['text'] ?? ''
        : reply != null
        ? reply['text'] ?? ''
        : message.text;
    final hasMediaCaption = hasVisualMedia && visibleText.trim().isNotEmpty;
    final messageHeader = forward != null
        ? SizedBox(width: double.infinity, child: buildForwardBox(forward))
        : reply != null
        ? buildReplyBox(reply, sourceMessage: message)
        : null;

    Widget buildBodyText(String text) {
      return buildTextWithMeta(text, message, isMine);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!hasVisualMedia && messageHeader != null) messageHeader,

        if (!hasVisualMedia && visibleText.isNotEmpty)
          buildBodyText(visibleText),
        if (!hasVisualMedia &&
            message.audio == null &&
            message.file == null &&
            firstVideoLink(visibleText) != null)
          VideoLinkPreview(text: visibleText),

        if (message.image != null) ...[
          Stack(
            children: [
              ChatImagePreview(
                imageUrl: ApiConfig.fileUrl(message.image),
                caption: hasMediaCaption ? visibleText : '',
                maxWidth: imageMaxWidth,
                maxHeight: imageMaxHeight,
                header: messageHeader,
                onTap: isGif ? null : () => openChatImageGallery(message),
                onLongPressStart: (details) {
                  HapticFeedback.lightImpact();
                  showMessageOptionsAt(details.globalPosition, message, isMine);
                },
              ),
              if (isGif)
                Positioned(
                  top: 6,
                  right: 6,
                  child: buildVisualMediaMenuButton(message, isMine),
                ),
              if (!hasMediaCaption)
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: buildMediaMessageMeta(message, isMine),
                ),
            ],
          ),
        ],

        if (message.video != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              children: [
                VideoMessagePreview(
                  key: ValueKey('message-video-${message.id}'),
                  videoUrl: ApiConfig.fileUrl(message.video),
                  initialAspectRatio: message.videoAspectRatio,
                  maxWidth: videoMaxWidth,
                  maxHeight: videoMaxHeight,
                  header: messageHeader,
                  onLongPressStart: (details) {
                    HapticFeedback.lightImpact();
                    showMessageOptionsAt(
                      details.globalPosition,
                      message,
                      isMine,
                    );
                  },
                  onTap: () {
                    Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute(
                        builder: (_) => VideoViewScreen(
                          videoUrl: ApiConfig.fileUrl(message.video),
                        ),
                      ),
                    );
                  },
                ),
                if (!hasMediaCaption)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: buildMediaMessageMeta(message, isMine),
                  ),
              ],
            ),
          ),
        ],

        if (hasMediaCaption)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 7),
            child: buildTextWithMeta(visibleText, message, isMine),
          ),

        if (message.audio != null) ...[
          withAttachmentMenu(
            message: message,
            isMine: isMine,
            child: AudioMessagePlayer(
              audioUrl: ApiConfig.fileUrl(message.audio),
              duration: message.audioDuration,
              isMine: isMine,
              createdAt: message.createdAt,
              status: message.status,
              messageId: message.id,
              conversationId: widget.conversation.id,
              senderName: message.displayName ?? message.username,
              senderAvatarUrl: ApiConfig.fileUrl(message.avatar),
            ),
          ),
        ],

        if (message.file != null) ...[
          const SizedBox(height: 6),
          if ((message.fileMime ?? '').startsWith('audio/'))
            withAttachmentMenu(
              message: message,
              isMine: isMine,
              child: AudioMessagePlayer(
                audioUrl: ApiConfig.fileUrl(message.file),
                duration: message.audioDuration,
                isMine: isMine,
                createdAt: message.createdAt,
                status: message.status,
                isMusic: true,
                title: parseTrackInfo(message.fileName).title,
                artist: parseTrackInfo(message.fileName).artist,
                onPrepareMusic: () => prepareMusicPlaylist(message),
                messageId: message.id,
                conversationId: widget.conversation.id,
                senderName: message.displayName ?? message.username,
                senderAvatarUrl: ApiConfig.fileUrl(message.avatar),
              ),
            )
          else
            withAttachmentMenu(
              message: message,
              isMine: isMine,
              child: InkWell(
                onTap: () => openMessageFile(message),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 210),
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.insert_drive_file_outlined,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 26),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                message.fileName ?? context.tr('file'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (message.fileSize > 0)
                                Text(
                                  formatFileSize(message.fileSize),
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                        .withValues(alpha: 0.62),
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],

        if (message.text.isEmpty &&
            message.image == null &&
            message.video == null &&
            message.audio == null &&
            message.file == null) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: buildMessageMeta(message, isMine),
          ),
        ],
      ],
    );
  }

  Widget buildPendingMediaBubble(_PendingMediaUpload upload) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final progress = upload.totalBytes <= 0
        ? 0.0
        : (upload.sentBytes / upload.totalBytes).clamp(0.0, 1.0);
    final screenSize = MediaQuery.sizeOf(context);
    final previewSize = calculateVideoPreviewSize(
      upload.isVideo ? upload.aspectRatio : 1.5,
      maxWidth: upload.isVideo ? screenSize.width * 0.88 : 240,
      maxHeight: upload.isVideo ? screenSize.height * 0.58 : 360,
    );

    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        width: previewSize.width + 12,
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xff1f5139) : AppColors.myBubble,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(18),
            bottomRight: Radius.circular(6),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (upload.caption.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 5, 8, 8),
                child: Text(
                  upload.caption,
                  style: TextStyle(color: colors.onSurface, fontSize: 16),
                ),
              ),
            ],
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: previewSize.width,
                    height: previewSize.height,
                    child: upload.isVideo
                        ? const ColoredBox(
                            color: Colors.black,
                            child: Icon(
                              Icons.videocam_rounded,
                              color: Colors.white54,
                              size: 48,
                            ),
                          )
                        : Image.file(File(upload.path), fit: BoxFit.cover),
                  ),
                  Container(
                    width: 60,
                    height: 60,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.58),
                      shape: BoxShape.circle,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: upload.prepared ? progress : null,
                          strokeWidth: 3,
                          color: Colors.white,
                          backgroundColor: Colors.white24,
                        ),
                        const Icon(
                          Icons.arrow_upward_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 7,
                    child: Text(
                      upload.prepared
                          ? '${formatFileSize(upload.sentBytes)} / ${formatFileSize(upload.totalBytes)}'
                          : formatFileSize(upload.totalBytes),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> openUserProfile(String username) async {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      BottomNavVisibilityService.show();
    });

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => UserProfileScreen(username: username)),
    );

    if (mounted) {
      BottomNavVisibilityService.hide();
    }
  }

  Future<void> openMentionPrivateChat(String username) async {
    try {
      final profile = await ProfileService().getUserProfile(username);
      if (!mounted || profile.id <= 0 || profile.id == currentUserId) return;

      final createdConversation = await ChatService().createConversation(
        profile.id,
      );
      if (!mounted) return;
      final conversation = ConversationModel(
        id: createdConversation.id,
        userId: profile.id,
        displayName: profile.displayName ?? profile.username,
        username: profile.username,
        avatar: profile.avatar,
        lastSeen: createdConversation.lastSeen,
        unreadCount: createdConversation.unreadCount,
        mentionUnreadCount: createdConversation.mentionUnreadCount,
        type: createdConversation.type,
      );
      await Navigator.push(
        context,
        ChatScreen.route(
          conversation: conversation,
          restoreBottomNavigationOnDispose: false,
        ),
      );
      // The group chat underneath is still open, so keep the root navigation
      // hidden when the nested private chat is closed.
      if (mounted) BottomNavVisibilityService.hide();
    } catch (_) {
      // A mention can point to a deleted or inaccessible account.
    }
  }

  void openMessageSender(MessageModel message) {
    final username = message.username;
    if (username == null) return;

    openUserProfile(username);
  }

  Widget buildCallEventBubble(MessageModel message, CallEventInfo event) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isOutgoing = event.isOutgoingFor(currentUserId);
    final accent = callEventAccent(event);
    final duration = callDurationText(event.durationSeconds);
    final metaText = duration.isEmpty
        ? messageTime(message)
        : '${messageTime(message)}, $duration';

    return Align(
      alignment: isOutgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 10),
        constraints: BoxConstraints(
          minWidth: 190,
          maxWidth: MediaQuery.of(context).size.width * 0.68,
        ),
        decoration: BoxDecoration(
          color: isOutgoing
              ? (isDark ? const Color(0xff1f5139) : AppColors.myBubble)
              : colors.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isOutgoing ? 18 : 6),
            bottomRight: Radius.circular(isOutgoing ? 6 : 18),
          ),
          border: !isOutgoing && isDark
              ? Border.all(color: colors.outline.withValues(alpha: 0.35))
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    callEventTitle(event),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        callEventDirectionIcon(event),
                        size: 16,
                        color: accent,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          metaText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.onSurface.withValues(alpha: 0.58),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Material(
              color: Colors.transparent,
              child: InkResponse(
                onTap: () => startCallFromHistory(event),
                radius: 24,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    event.isVideo ? Icons.videocam_rounded : Icons.call_rounded,
                    color: const Color(0xff2f80ed),
                    size: 28,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildGroupMessageAvatar(MessageModel message) {
    final name = message.displayName ?? message.username ?? '?';
    final identityKey = message.username ?? name;
    final online = onlineUsers.contains(message.senderId.toString());

    return GestureDetector(
      onTap: () => openMessageSender(message),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: IdentityColors.avatarBackground(identityKey),
            foregroundColor: IdentityColors.avatarForeground,
            backgroundImage: cachedImageProvider(
              message.avatar == null ? null : ApiConfig.fileUrl(message.avatar),
            ),
            child: message.avatar == null
                ? Text(
                    name[0].toUpperCase(),
                    style: const TextStyle(
                      color: IdentityColors.avatarForeground,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : null,
          ),
          if (online)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: AppColors.online,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).colorScheme.surface,
                    width: 1.5,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget buildReactionAvatars(MessageReactionModel reaction) {
    final users = reaction.users.take(3).toList();
    if (users.isEmpty) {
      return reaction.count > 1
          ? Text(' ${reaction.count}', style: const TextStyle(fontSize: 13))
          : const SizedBox.shrink();
    }

    const avatarSize = 20.0;
    const overlap = 7.0;
    final width = avatarSize + (users.length - 1) * (avatarSize - overlap);
    return SizedBox(
      width: width,
      height: avatarSize,
      child: Stack(
        children: [
          for (var index = 0; index < users.length; index++)
            Positioned(
              left: index * (avatarSize - overlap),
              child: Builder(
                builder: (context) {
                  final user = users[index];
                  final name = user.displayName ?? user.username ?? 'U';
                  return CircleAvatar(
                    radius: avatarSize / 2,
                    backgroundColor: IdentityColors.avatarBackground(
                      user.username ?? name,
                    ),
                    backgroundImage: cachedImageProvider(
                      user.avatar == null
                          ? null
                          : ApiConfig.fileUrl(user.avatar),
                    ),
                    child: user.avatar == null
                        ? Text(
                            name[0].toUpperCase(),
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          )
                        : null,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget buildGroupMemberAddedEvent(GroupMemberAddedEvent event) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark
        ? const Color(0xfff8fafc)
        : const Color(0xff111827);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xff242424) : Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${context.tr('group_member_added_before')} ',
                style: TextStyle(color: textColor, fontSize: 13),
              ),
              InkWell(
                onTap: event.username.isEmpty
                    ? null
                    : () => openUserProfile(event.username),
                child: Text(
                  event.name,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                ' ${context.tr('group_member_added_after')}',
                style: TextStyle(color: textColor, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildMessageBubble(MessageModel message, bool isMine) {
    final memberEvent = GroupMemberAddedEvent.tryParse(message.text);
    if (memberEvent != null && widget.conversation.isGroup) {
      return buildGroupMemberAddedEvent(memberEvent);
    }

    final callEvent = CallEventInfo.tryParse(message.text);
    if (callEvent != null && !widget.conversation.isGroup) {
      return buildCallEventBubble(message, callEvent);
    }

    final showGroupAuthor = widget.conversation.isGroup && !isMine;
    final isAudioMessage = message.audio != null;
    final isVisualMediaMessage = message.image != null || message.video != null;
    final isTrackMessage =
        message.file != null && (message.fileMime ?? '').startsWith('audio/');
    final audioBubbleWidth = MediaQuery.of(context).size.width * 0.8;
    final trackWidth = isTrackMessage ? trackBubbleWidth(message) : null;
    final mediaBubbleWidth = isTrackMessage ? trackWidth : audioBubbleWidth;
    final isAudioLikeMessage = isAudioMessage || isTrackMessage;
    final visualMediaMaxWidth =
        MediaQuery.sizeOf(context).width * (message.image != null ? 0.8 : 0.9);
    final reactions = message.reactions
        .where((item) => item.reaction.isNotEmpty && item.count > 0)
        .toList();
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bubbleContent = GestureDetector(
      onLongPressStart: (details) {
        HapticFeedback.lightImpact();
        showMessageOptionsAt(details.globalPosition, message, isMine);
      },
      onDoubleTap: () => setMessageReaction(message, heartReaction),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: isAudioLikeMessage
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 4)
            : isVisualMediaMessage
            ? const EdgeInsets.all(1)
            : const EdgeInsets.all(12),
        width: isAudioLikeMessage ? mediaBubbleWidth : null,
        constraints: BoxConstraints(
          minWidth: isTrackMessage
              ? MediaQuery.of(context).size.width * 0.4
              : isAudioMessage
              ? 180
              : 0,
          maxWidth: isAudioLikeMessage
              ? audioBubbleWidth
              : isVisualMediaMessage
              ? visualMediaMaxWidth
              : 280,
        ),
        decoration: BoxDecoration(
          color: isMine
              ? (isDark ? const Color(0xff1f5139) : AppColors.myBubble)
              : colors.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMine ? 18 : 6),
            bottomRight: Radius.circular(isMine ? 6 : 18),
          ),
          border: isMine || !isDark ? null : Border.all(color: colors.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showGroupAuthor) ...[
              GestureDetector(
                onTap: () => openMessageSender(message),
                child: Text(
                  message.displayName ?? message.username ?? 'User',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: IdentityColors.nameColor(
                      context,
                      message.username ??
                          message.displayName ??
                          message.senderId.toString(),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
            ],
            buildMessageContent(message, isMine),
          ],
        ),
      ),
    );
    final bubble = Column(
      crossAxisAlignment: isMine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        bubbleContent,
        if (reactions.isNotEmpty)
          Transform.translate(
            offset: const Offset(0, -10),
            child: Container(
              margin: EdgeInsets.only(
                right: isMine ? 8 : 0,
                left: isMine ? 0 : 8,
                bottom: 6,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
                border: isDark ? Border.all(color: colors.outline) : null,
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: reactions.map((item) {
                  return GestureDetector(
                    onTap: () => showMessageReactionsSheet(message),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.reaction,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: item.reactedByMe
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          if (widget.conversation.isGroup) ...[
                            const SizedBox(width: 3),
                            buildReactionAvatars(item),
                          ] else if (item.count > 1)
                            Text(
                              ' ${item.count}',
                              style: const TextStyle(fontSize: 13),
                            ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
      ],
    );

    final alignedBubble = !showGroupAuthor
        ? Align(
            alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
            child: bubble,
          )
        : Align(
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: buildGroupMessageAvatar(message),
                ),
                const SizedBox(width: 8),
                Flexible(child: bubble),
              ],
            ),
          );

    return SwipeMessageReply(
      key: ValueKey('swipe-reply-${message.id}'),
      onReply: () => beginReply(message),
      onBackDragUpdate: updateBackSwipe,
      onBackDragEnd: finishBackSwipe,
      child: alignedBubble,
    );
  }

  List<_ChatTimelineItem> buildChatTimeline(List<MessageModel> messages) {
    final timeline = <_ChatTimelineItem>[];

    for (final message in messages) {
      final batchId = message.mediaBatchId;
      final isAlbumPhoto =
          batchId != null &&
          batchId.isNotEmpty &&
          message.image != null &&
          !isGifMessage(message);

      if (isAlbumPhoto &&
          timeline.isNotEmpty &&
          timeline.last.mediaBatchId == batchId &&
          timeline.last.messages.length < 10) {
        timeline.last.messages.add(message);
      } else {
        timeline.add(
          _ChatTimelineItem(
            messages: [message],
            mediaBatchId: isAlbumPhoto ? batchId : null,
          ),
        );
      }
    }

    return timeline;
  }

  List<int> photoAlbumRowSizes(int count) {
    return switch (count) {
      2 => const [2],
      3 => const [1, 2],
      4 => const [2, 2],
      5 => const [2, 3],
      6 => const [3, 3],
      7 => const [2, 2, 3],
      8 => const [2, 3, 3],
      9 => const [3, 3, 3],
      10 => const [2, 2, 3, 3],
      _ => [count],
    };
  }

  Widget buildPhotoAlbumGrid(
    List<MessageModel> album,
    bool isMine, {
    required bool showMessageMeta,
  }) {
    final rowSizes = photoAlbumRowSizes(album.length);
    final rows = <List<MessageModel>>[];
    var offset = 0;
    for (final size in rowSizes) {
      rows.add(album.sublist(offset, offset + size));
      offset += size;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) ...[
            SizedBox(
              height: rows[rowIndex].length == 1 ? 185 : 132,
              child: Row(
                children: [
                  for (
                    var column = 0;
                    column < rows[rowIndex].length;
                    column++
                  ) ...[
                    if (column > 0) const SizedBox(width: 2),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            openChatImageGallery(rows[rowIndex][column]),
                        onLongPressStart: (details) {
                          HapticFeedback.lightImpact();
                          showMessageOptionsAt(
                            details.globalPosition,
                            rows[rowIndex][column],
                            isMine,
                          );
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CachedAppImage(
                              imageUrl: ApiConfig.fileUrl(
                                rows[rowIndex][column].image,
                              ),
                              fit: BoxFit.cover,
                              memCacheWidth: 720,
                            ),
                            if (showMessageMeta &&
                                identical(rows[rowIndex][column], album.last))
                              Positioned(
                                right: 6,
                                bottom: 5,
                                child: buildMediaMessageMeta(
                                  rows[rowIndex][column],
                                  isMine,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (rowIndex < rows.length - 1) const SizedBox(height: 2),
          ],
        ],
      ),
    );
  }

  Widget buildPhotoAlbumBubble(List<MessageModel> album, bool isMine) {
    final firstMessage = album.first;
    final lastMessage = album.last;
    final showGroupAuthor = widget.conversation.isGroup && !isMine;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reply = parseReplyMessage(firstMessage.text);
    final forward = parseForwardMessage(firstMessage.text);
    final caption = forward != null
        ? forward['text'] ?? ''
        : reply != null
        ? reply['text'] ?? ''
        : firstMessage.text;
    final messageHeader = forward != null
        ? buildForwardBox(forward)
        : reply != null
        ? buildReplyBox(reply, sourceMessage: firstMessage)
        : null;
    final reactions = lastMessage.reactions
        .where((item) => item.reaction.isNotEmpty && item.count > 0)
        .toList();

    final content = GestureDetector(
      onDoubleTap: () => setMessageReaction(lastMessage, heartReaction),
      child: Container(
        width: MediaQuery.sizeOf(context).width * 0.84,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: isMine
              ? (isDark ? const Color(0xff1f5139) : AppColors.myBubble)
              : colors.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMine ? 18 : 6),
            bottomRight: Radius.circular(isMine ? 6 : 18),
          ),
          border: isMine || !isDark ? null : Border.all(color: colors.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showGroupAuthor)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                child: GestureDetector(
                  onTap: () => openMessageSender(firstMessage),
                  child: Text(
                    firstMessage.displayName ?? firstMessage.username ?? 'User',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: IdentityColors.nameColor(
                        context,
                        firstMessage.username ??
                            firstMessage.displayName ??
                            firstMessage.senderId.toString(),
                      ),
                    ),
                  ),
                ),
              ),
            if (messageHeader != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(5, 4, 5, 5),
                child: SizedBox(width: double.infinity, child: messageHeader),
              ),
            buildPhotoAlbumGrid(
              album,
              isMine,
              showMessageMeta: caption.trim().isEmpty,
            ),
            if (caption.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
                child: buildTextWithMeta(caption, lastMessage, isMine),
              ),
          ],
        ),
      ),
    );

    final albumWithReactions = Column(
      crossAxisAlignment: isMine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        content,
        if (reactions.isNotEmpty)
          Transform.translate(
            offset: const Offset(0, -10),
            child: GestureDetector(
              onTap: () => showMessageReactionsSheet(lastMessage),
              child: Container(
                margin: EdgeInsets.only(
                  right: isMine ? 8 : 0,
                  left: isMine ? 0 : 8,
                  bottom: 6,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                  border: isDark ? Border.all(color: colors.outline) : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final reaction in reactions) ...[
                      Text(
                        reaction.reaction,
                        style: const TextStyle(fontSize: 16),
                      ),
                      if (reaction.count > 1)
                        Text(
                          ' ${reaction.count}',
                          style: const TextStyle(fontSize: 13),
                        ),
                      const SizedBox(width: 3),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );

    final aligned = Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: showGroupAuthor
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: buildGroupMessageAvatar(firstMessage),
                ),
                const SizedBox(width: 8),
                Flexible(child: albumWithReactions),
              ],
            )
          : albumWithReactions,
    );

    return SwipeMessageReply(
      key: ValueKey('swipe-album-${lastMessage.mediaBatchId}'),
      onReply: () => beginReply(lastMessage),
      onBackDragUpdate: updateBackSwipe,
      onBackDragEnd: finishBackSwipe,
      child: aligned,
    );
  }

  void beginReply(MessageModel message) {
    setState(() {
      replyTo = message;
      editingMessage = null;
    });
    textFocusNode.requestFocus();
  }

  void updateBackSwipe(double delta) {
    if (delta <= 0 && backSwipeOffset <= 0) return;
    final width = MediaQuery.sizeOf(context).width;
    setState(() {
      backSwipeActive = true;
      backSwipeOffset = (backSwipeOffset + delta).clamp(0.0, width);
    });
  }

  void finishBackSwipe(double velocity) {
    if (!mounted) return;
    final width = MediaQuery.sizeOf(context).width;
    final shouldPop = backSwipeOffset > width * 0.24 || velocity > 700;
    if (shouldPop) {
      setState(() {
        backSwipeActive = false;
        backSwipeOffset = width;
      });
      Future.delayed(const Duration(milliseconds: 120), () {
        if (mounted) Navigator.maybePop(context);
      });
      return;
    }

    setState(() {
      backSwipeActive = false;
      backSwipeOffset = 0;
    });
  }

  Widget buildEditingPreview() {
    if (editingMessage == null) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foregroundColor = isDark
        ? const Color(0xffdbeafe)
        : const Color(0xff1e3a5f);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xff172a45) : const Color(0xffeff6ff),
        borderRadius: BorderRadius.circular(12),
        border: const Border(
          left: BorderSide(color: AppColors.primary, width: 4),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.edit, size: 18, color: foregroundColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              editingMessage!.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: foregroundColor),
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: foregroundColor),
            onPressed: () {
              setState(() {
                editingMessage = null;
                textController.clear();
                mentionQuery = null;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget buildReplyPreview() {
    if (replyTo == null) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    final author = messageAuthor(replyTo!);
    final mediaPreview = compactPreviewForMessage(replyTo!);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: colors.primary, width: 4)),
      ),
      child: Row(
        children: [
          Icon(Icons.reply_rounded, size: 20, color: colors.primary),
          const SizedBox(width: 10),
          if (mediaPreview != null) ...[
            CompactMediaPreview(
              type: mediaPreview.type,
              mediaUrl: ApiConfig.fileUrl(mediaPreview.path),
              width: 42,
              height: 42,
              borderRadius: BorderRadius.circular(7),
            ),
            const SizedBox(width: 9),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('replying_to', values: {'name': author}),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  messagePreview(replyTo!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 36, height: 36),
            padding: EdgeInsets.zero,
            color: colors.onSurfaceVariant,
            icon: const Icon(Icons.close, size: 22),
            onPressed: () {
              setState(() {
                replyTo = null;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget buildForwardModal() {
    if (forwardMessageData == null) {
      return const SizedBox.shrink();
    }

    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<List<ConversationModel>>(
      future: ChatService().getConversations(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return Positioned.fill(
            child: Container(
              color: Colors.black54,
              child: const Center(child: CircularProgressIndicator()),
            ),
          );
        }

        final conversations = snapshot.data!
            .where((c) => c.id != widget.conversation.id)
            .toList();

        return Positioned.fill(
          child: Container(
            color: Colors.black54,
            child: Center(
              child: Container(
                width: 330,
                constraints: const BoxConstraints(maxHeight: 500),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      context.tr('forward_message'),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (conversations.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          context.tr('no_other_conversations'),
                          style: TextStyle(color: colors.onSurface),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: conversations.length,
                          itemBuilder: (context, index) {
                            final c = conversations[index];
                            final avatarUrl = ApiConfig.fileUrl(c.avatar);
                            final identityKey =
                                c.username ??
                                c.userId?.toString() ??
                                c.id.toString();

                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor:
                                    IdentityColors.avatarBackground(
                                      identityKey,
                                    ),
                                foregroundColor:
                                    IdentityColors.avatarForeground,
                                backgroundImage: cachedImageProvider(avatarUrl),
                                child: avatarUrl.isEmpty
                                    ? Text(
                                        (c.displayName ?? c.username ?? '?')[0],
                                      )
                                    : null,
                              ),
                              title: Text(
                                c.displayName ?? c.username ?? 'User',
                                style: TextStyle(color: colors.onSurface),
                              ),
                              onTap: () {
                                sendForwardMessage(c);
                              },
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          forwardMessageData = null;
                        });
                      },
                      child: Text(context.tr('cancel')),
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

  Future<void> startPrivateCall(bool video) async {
    if (!await ensureInteractionAllowed()) return;
    if (!mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final canStart = await FullScreenCallPermissionService.prepareOutgoingCall(
      context,
    );
    if (!canStart || !navigator.mounted) return;

    await navigator.push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) =>
            CallScreen(conversation: widget.conversation, isVideo: video),
      ),
    );
  }

  Widget buildChatHeader(String title) {
    final status = chatStatusText();
    final isTyping = widget.conversation.isGroup
        ? typingUserId != null
        : typingUserId == widget.conversation.userId?.toString();
    final avatarUrl = widget.conversation.isSaved
        ? null
        : widget.conversation.avatar == null
        ? null
        : ApiConfig.fileUrl(widget.conversation.avatar);
    final identityKey = widget.conversation.username ?? title;

    final header = Row(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: widget.conversation.isSaved
                  ? const Color(0xff35a7e7)
                  : IdentityColors.avatarBackground(identityKey),
              foregroundColor: IdentityColors.avatarForeground,
              backgroundImage: cachedImageProvider(avatarUrl),
              child: widget.conversation.isSaved
                  ? const Icon(
                      Icons.bookmark_border,
                      color: Colors.white,
                      size: 22,
                    )
                  : avatarUrl == null
                  ? Text(
                      title.isEmpty ? '?' : title[0].toUpperCase(),
                      style: const TextStyle(
                        fontSize: 14,
                        color: IdentityColors.avatarForeground,
                      ),
                    )
                  : null,
            ),
            if (peerIsOnline)
              Positioned(
                right: -1,
                bottom: -1,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: AppColors.online,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (status.isNotEmpty)
                Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: isTyping
                        ? AppColors.online
                        : peerIsOnline
                        ? AppColors.online
                        : AppColors.muted,
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    if (widget.conversation.isGroup) {
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () async {
          final shouldClose = await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (_) => GroupInfoScreen(
                conversation: widget.conversation,
                onlineUsers: onlineUsers,
              ),
            ),
          );

          if (shouldClose == true && mounted) {
            Navigator.pop(context, true);
          }
        },
        child: header,
      );
    }

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        final contactResult = await Navigator.push<Object?>(
          context,
          MaterialPageRoute(
            builder: (_) => ContactInfoScreen(
              conversation: widget.conversation,
              isOnline: peerIsOnline,
              lastSeen:
                  lastSeenMap[widget.conversation.userId?.toString()] ??
                  widget.conversation.lastSeen,
              onCall: startPrivateCall,
            ),
          ),
        );
        // Every route opened from an active chat must return to the chat's
        // hidden root navigation state. This also protects against nested
        // profile routes changing the shared navigation visibility.
        if (mounted) BottomNavVisibilityService.hide();
        if (contactResult is Map && mounted) {
          final messageId = int.tryParse('${contactResult['messageId']}');
          final createdAtMs = int.tryParse('${contactResult['createdAtMs']}');
          if (messageId != null && createdAtMs != null) {
            final createdAt = DateTime.fromMillisecondsSinceEpoch(
              createdAtMs,
              isUtc: true,
            ).toLocal();
            await revealReplyTarget(
              {'messageId': '$messageId', 'createdAtMs': '$createdAtMs'},
              allowSourceTarget: true,
              sourceMessage: MessageModel(
                id: messageId,
                senderId: 0,
                text: '',
                status: 'read',
                createdAt: createdAt,
                audioDuration: 0,
              ),
            );
          }
        }
        if (contactResult == true && mounted) Navigator.pop(context, true);
      },
      child: header,
    );
  }

  Widget buildMentionSuggestions() {
    final query = mentionQuery ?? '';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final members = mentionMembers.where((member) {
      if (member.username == null || member.username!.isEmpty) return false;
      final name = '${member.displayName ?? ''} ${member.username ?? ''}'
          .toLowerCase();
      return name.contains(query);
    }).toList();
    final allTitle = switch (AppLanguage.instance.code) {
      'uk' => 'Усіх',
      'ru' => 'Всех',
      _ => 'Everyone',
    };
    final allSubtitle = switch (AppLanguage.instance.code) {
      'uk' => 'Згадати всіх учасників цього чату',
      'ru' => 'Упомянуть всех участников этого чата',
      _ => 'Mention everyone in this chat',
    };

    return Container(
      constraints: const BoxConstraints(maxHeight: 270),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: (isDark ? const Color(0xff374151) : const Color(0xffe2e8f0))
            .withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2A000000),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: loadingMentionMembers
          ? const Padding(
              padding: EdgeInsets.all(22),
              child: Center(child: CircularProgressIndicator()),
            )
          : ListView.builder(
              shrinkWrap: true,
              itemCount: members.length + 1,
              itemBuilder: (_, index) {
                if (index == 0) {
                  return ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.groups_outlined),
                    ),
                    title: Text('@$allTitle'),
                    subtitle: Text(allSubtitle),
                    onTap: () => insertMention('all'),
                  );
                }
                final member = members[index - 1];
                final name = member.displayName ?? member.username ?? 'User';
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: IdentityColors.avatarBackground(
                      member.username ?? name,
                    ),
                    backgroundImage: cachedImageProvider(
                      member.avatar == null
                          ? null
                          : ApiConfig.fileUrl(member.avatar),
                    ),
                    child: member.avatar == null
                        ? Text(
                            name[0].toUpperCase(),
                            style: const TextStyle(color: Colors.white),
                          )
                        : null,
                  ),
                  title: Text(name),
                  subtitle: member.username == null
                      ? null
                      : Text('@${member.username}'),
                  onTap: () => insertMention(member.username!),
                );
              },
            ),
    );
  }

  Widget buildInputArea() {
    final hasText = textController.text.trim().isNotEmpty;
    final hasSelectedMedia =
        selectedMediaPath != null || selectedMediaItems.isNotEmpty;
    final hasSelectedFile = selectedFilePath != null;
    final hasSelectedAttachment = hasSelectedMedia || hasSelectedFile;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final bottomPadding = bottomInset > 8 ? bottomInset - 8 : 0.0;
    final expandedPickerHeight =
        (MediaQuery.sizeOf(context).height -
                MediaQuery.paddingOf(context).top -
                kToolbarHeight -
                72 -
                bottomPadding)
            .clamp(320.0, MediaQuery.sizeOf(context).height)
            .toDouble();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            buildEditingPreview(),
            buildReplyPreview(),

            if (isRecording)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xff2a1719)
                      : const Color(0xfffff1f2),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.fiber_manual_record,
                      color: Colors.red,
                      size: 14,
                    ),
                    const SizedBox(width: 8),
                    Text(context.tr('recording')),
                    const Spacer(),
                    Text(
                      formatRecordingDuration(recordedDuration),
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),

            if (recordedAudioPath != null && !isRecording)
              LocalAudioPreview(
                filePath: recordedAudioPath!,
                duration: recordedDuration,
                onDelete: deleteRecordedAudio,
                onSend: sendRecordedAudio,
                sending: sending,
              ),

            if (hasSelectedAttachment)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xff1a1a1a)
                      : const Color(0xfff3f4f6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 64,
                        height: 64,
                        child: hasSelectedMedia
                            ? selectedMediaIsVideo
                                  ? const ColoredBox(
                                      color: Colors.black,
                                      child: Icon(
                                        Icons.play_circle_fill,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Image.file(
                                      File(selectedMediaPath!),
                                      fit: BoxFit.cover,
                                    )
                            : ColoredBox(
                                color: Theme.of(
                                  context,
                                ).colorScheme.primary.withValues(alpha: 0.12),
                                child: Icon(
                                  selectedFileIsMusic
                                      ? Icons.music_note
                                      : Icons.insert_drive_file_outlined,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        hasSelectedMedia
                            ? selectedMediaIsVideo
                                  ? context.tr('video')
                                  : selectedMediaItems.length > 1
                                  ? '${context.tr('photo')} x${selectedMediaItems.length}'
                                  : context.tr('photo')
                            : selectedFileName ??
                                  (selectedFileIsMusic
                                      ? context.tr('music')
                                      : context.tr('file')),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: context.tr('delete'),
                      onPressed: () => setState(() {
                        selectedMediaPath = null;
                        selectedMediaIsVideo = false;
                        selectedMediaItems = [];
                        selectedFilePath = null;
                        selectedFileName = null;
                        selectedFileIsMusic = false;
                      }),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),

            if (widget.conversation.isGroup && mentionQuery != null)
              buildMentionSuggestions(),

            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(25),
                      border: isDark
                          ? Border.all(
                              color: Theme.of(context).colorScheme.outline,
                            )
                          : null,
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x14000000),
                          blurRadius: 12,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        IconButton(
                          onPressed: isRecording || recordedAudioPath != null
                              ? null
                              : showEmojiPicker
                              ? toggleEmojiPicker
                              : hasText
                              ? toggleEmojiPicker
                              : openGifPicker,
                          icon: showEmojiPicker || hasText
                              ? Icon(
                                  showEmojiPicker
                                      ? Icons.keyboard_alt_outlined
                                      : Icons.emoji_emotions_outlined,
                                  color: AppColors.muted,
                                )
                              : const ImageIcon(
                                  AssetImage('assets/giphy_input_icon.png'),
                                  color: AppColors.muted,
                                  size: 22,
                                ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: textController,
                            focusNode: textFocusNode,
                            minLines: 1,
                            maxLines: 4,
                            enabled: !isRecording && recordedAudioPath == null,
                            onChanged: handleTextChanged,
                            onTap: () {
                              if (showEmojiPicker) {
                                setState(() {
                                  showEmojiPicker = false;
                                  gifSearchExpanded = false;
                                  gifSearchKeyboardVisible = false;
                                });
                              }
                            },
                            decoration: InputDecoration(
                              hintText: editingMessage != null
                                  ? context.tr('edit_message')
                                  : context.tr('write_message'),
                              hintStyle: const TextStyle(
                                color: AppColors.muted,
                                fontSize: 16,
                              ),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 14,
                              ),
                            ),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w400,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                        if (!hasText && !hasSelectedAttachment)
                          IconButton(
                            onPressed: sending ? null : showAttachmentPicker,
                            icon: const Icon(
                              Icons.attach_file,
                              color: AppColors.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 56,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: sending
                        ? null
                        : isRecording
                        ? stopRecording
                        : hasSelectedAttachment
                        ? sendSelectedAttachment
                        : textController.text.trim().isNotEmpty
                        ? sendMessage
                        : startRecording,
                    style: ElevatedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: const CircleBorder(),
                      elevation: 3,
                    ),
                    child: Icon(
                      isRecording
                          ? Icons.stop
                          : hasSelectedAttachment
                          ? Icons.send
                          : hasText
                          ? Icons.send
                          : Icons.mic,
                      size: isRecording
                          ? 28
                          : hasSelectedAttachment || hasText
                          ? 27
                          : 36,
                    ),
                  ),
                ),
              ],
            ),
            if (showEmojiPicker)
              SimpleEmojiPicker(
                height: gifSearchExpanded ? expandedPickerHeight : 360,
                onEmojiSelected: insertEmoji,
                onGifSelected: sendGif,
                startOnGif: gifPickerStartsOnGif,
                gifSearchExpanded: gifSearchExpanded,
                onGifSearchRequested: openExpandedGifSearch,
              ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    // Covers system gestures and any programmatic route removal that bypasses
    // the normal back callback. The future is shared with the normal path.
    unawaited(markPrivateConversationReadOnExit());
    WidgetsBinding.instance.removeObserver(this);
    PushService.setActiveConversation(null);
    typingTimer?.cancel();
    recordingTimer?.cancel();
    unawaited(setRecordingScreenAwake(false));
    floatingDateTimer?.cancel();
    if (currentUserId != null) {
      socket.emit('stopTyping', {
        'conversationId': widget.conversation.id,
        'userId': currentUserId,
      });
    }
    socket.unlisten('onlineUsers', handleOnlineUsers);
    socket.unlisten('userOnline', handleUserOnline);
    socket.unlisten('userOffline', handleUserOffline);
    socket.unlisten('typing', handleTyping);
    socket.unlisten('stopTyping', handleStopTyping);
    socket.unlisten('newMessage', handleNewMessage);
    socket.unlisten('messageRequestResolved', handleMessageRequestResolved);
    socket.unlisten('messageDeleted', handleMessageDeleted);
    socket.unlisten('messageReactionUpdated', handleMessageReactionUpdated);
    socket.unlisten('messagesRead', handleMessagesRead);
    socket.unlisten('messagesDelivered', handleMessagesDelivered);
    socket.unlisten('conversationCleared', handleConversationCleared);
    socket.unlisten('conversationDeleted', handleConversationCleared);
    socket.emit('leaveConversation', widget.conversation.id);
    scrollController.dispose();
    textController.dispose();
    textFocusNode.dispose();
    recorder.dispose();
    if (widget.restoreBottomNavigationOnDispose) {
      BottomNavVisibilityService.show();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.conversation.isSaved
        ? context.tr('saved_messages')
        : widget.conversation.displayName ??
              widget.conversation.username ??
              'Chat';
    if (messageRequestPending != false) {
      return Scaffold(
        appBar: AppBar(title: Text(title), leading: const BackButton()),
        body: messageRequestPending == true
            ? MessageRequestView(
                name: title,
                busy: messageRequestBusy,
                failed: messageRequestFailed,
                onAction: handleMessageRequestAction,
              )
            : Center(
                child: messageRequestFailed
                    ? TextButton(
                        onPressed: checkMessageRequest,
                        child: Text(context.tr('message_request_error')),
                      )
                    : const CircularProgressIndicator(),
              ),
      );
    }
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final estimatedInputHeight =
        (showEmojiPicker || gifSearchExpanded
            ? gifSearchExpanded
                  ? MediaQuery.sizeOf(context).height
                  : 390.0
            : 86.0) +
        bottomInset;
    final inputOverlayPadding =
        (inputAreaHeight > estimatedInputHeight
            ? inputAreaHeight
            : estimatedInputHeight) +
        10;

    return PopScope<Object?>(
      // Navigation is physically blocked while either picker mode is visible.
      // Closing a picker consumes that Back event; only a later Back press can
      // leave the chat after the UI has rebuilt in the closed state.
      canPop: !showEmojiPicker && !gifSearchExpanded,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) handleChatBackNavigation();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (details) {
          if (details.primaryDelta != null && details.primaryDelta! > 0) {
            updateBackSwipe(details.primaryDelta!);
          }
        },
        onHorizontalDragEnd: (details) {
          if (backSwipeOffset > 0) {
            finishBackSwipe(details.primaryVelocity ?? 0);
          }
        },
        child: AnimatedContainer(
          duration: backSwipeActive
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(backSwipeOffset, 0, 0),
          decoration: BoxDecoration(
            boxShadow: backSwipeOffset > 0
                ? const [
                    BoxShadow(
                      color: Color(0x33000000),
                      blurRadius: 18,
                      offset: Offset(-8, 0),
                    ),
                  ]
                : null,
          ),
          child: Scaffold(
            extendBody: true,
            backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xff000000)
                : AppColors.chatBackground,
            appBar: AppBar(
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  if (closeExpandedGifSearch()) return;
                  if (closeEmojiPickerIfOpen()) return;
                  Navigator.maybePop(context);
                },
              ),
              titleSpacing: 0,
              title: buildChatHeader(title),
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surface.withValues(alpha: 0.92),
              surfaceTintColor: Colors.transparent,
              actions: widget.conversation.isSaved
                  ? [
                      IconButton(
                        icon: const Icon(Icons.more_vert),
                        onPressed: showSavedChatOptions,
                      ),
                    ]
                  : widget.conversation.isGroup
                  ? []
                  : [
                      IconButton(
                        icon: const Icon(Icons.call_outlined),
                        onPressed: () async {
                          if (!await ensureInteractionAllowed()) return;
                          if (!context.mounted) return;
                          final navigator = Navigator.of(
                            context,
                            rootNavigator: true,
                          );
                          final canStart =
                              await FullScreenCallPermissionService.prepareOutgoingCall(
                                context,
                              );
                          if (!canStart || !navigator.mounted) return;

                          navigator.push(
                            MaterialPageRoute(
                              fullscreenDialog: true,
                              builder: (_) => CallScreen(
                                conversation: widget.conversation,
                                isVideo: false,
                              ),
                            ),
                          );
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.videocam_outlined),
                        onPressed: () async {
                          if (!await ensureInteractionAllowed()) return;
                          if (!context.mounted) return;
                          final navigator = Navigator.of(
                            context,
                            rootNavigator: true,
                          );
                          final canStart =
                              await FullScreenCallPermissionService.prepareOutgoingCall(
                                context,
                              );
                          if (!canStart || !navigator.mounted) return;

                          navigator.push(
                            MaterialPageRoute(
                              fullscreenDialog: true,
                              builder: (_) => CallScreen(
                                conversation: widget.conversation,
                                isVideo: true,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
            ),
            body: Column(
              children: [
                const GlobalAudioMiniPlayer(),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: hideInputs,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ChatBackground(
                            isDark:
                                Theme.of(context).brightness == Brightness.dark,
                          ),
                        ),
                        Positioned.fill(
                          child: FutureBuilder<List<MessageModel>>(
                            future: messagesFuture,
                            builder: (context, snapshot) {
                              final colors = Theme.of(context).colorScheme;
                              if (snapshot.connectionState ==
                                  ConnectionState.waiting) {
                                return const Center(
                                  child: CircularProgressIndicator(),
                                );
                              }

                              if (snapshot.hasError) {
                                return Center(
                                  child: Text(
                                    context.tr('no_internet_connection'),
                                  ),
                                );
                              }

                              final messages =
                                  liveMessages ?? snapshot.data ?? [];
                              final timeline = buildChatTimeline(messages);
                              if (messages.isEmpty &&
                                  pendingMediaUploads.isEmpty) {
                                return Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 32,
                                    ),
                                    child: Text(
                                      context.tr(
                                        widget.conversation.isSaved
                                            ? 'saved_messages_empty_hint'
                                            : 'no_messages',
                                      ),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                        fontSize: 16,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                );
                              }

                              return Stack(
                                children: [
                                  NotificationListener<UserScrollNotification>(
                                    onNotification: (_) {
                                      if (positioningInitialUnreadMessages &&
                                          initialUnreadPositionReady &&
                                          !initialUnreadPositionCancelled) {
                                        setState(() {
                                          initialUnreadPositionCancelled = true;
                                          positioningInitialUnreadMessages =
                                              false;
                                        });
                                      }
                                      return false;
                                    },
                                    child: Opacity(
                                      opacity:
                                          positioningInitialUnreadMessages &&
                                              !initialUnreadPositionReady
                                          ? 0
                                          : 1,
                                      child: ListView.builder(
                                        controller: scrollController,
                                        reverse: true,
                                        scrollCacheExtent:
                                            positioningInitialUnreadMessages
                                            ? const ScrollCacheExtent.pixels(
                                                1000000,
                                              )
                                            : null,
                                        padding: EdgeInsets.fromLTRB(
                                          12,
                                          showingCachedMessages ? 48 : 12,
                                          12,
                                          inputOverlayPadding,
                                        ),
                                        itemCount:
                                            timeline.length +
                                            pendingMediaUploads.length,
                                        itemBuilder: (context, index) {
                                          if (index <
                                              pendingMediaUploads.length) {
                                            final pending =
                                                pendingMediaUploads[pendingMediaUploads
                                                        .length -
                                                    1 -
                                                    index];
                                            return buildPendingMediaBubble(
                                              pending,
                                            );
                                          }

                                          final messageIndex =
                                              index -
                                              pendingMediaUploads.length;
                                          final realIndex =
                                              timeline.length -
                                              1 -
                                              messageIndex;
                                          final timelineItem =
                                              timeline[realIndex];
                                          final message =
                                              timelineItem.messages.last;
                                          final isMine =
                                              message.senderId == currentUserId;
                                          final showDateSeparator =
                                              realIndex == 0 ||
                                              !sameMessageDay(
                                                timelineItem
                                                    .messages
                                                    .first
                                                    .createdAt,
                                                timeline[realIndex - 1]
                                                    .messages
                                                    .last
                                                    .createdAt,
                                              );
                                          final highlighted = timelineItem
                                              .messages
                                              .any(
                                                (item) =>
                                                    item.id ==
                                                    highlightedMessageId,
                                              );
                                          final containsFirstUnread =
                                              initialUnreadMessageId != null &&
                                              timelineItem.messages.any(
                                                (item) =>
                                                    item.id ==
                                                    initialUnreadMessageId,
                                              );

                                          return KeyedSubtree(
                                            key: highlighted
                                                ? targetMessageKey
                                                : ValueKey(
                                                    'message-${message.id}',
                                                  ),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (showDateSeparator)
                                                  buildDateSeparator(
                                                    timelineItem
                                                        .messages
                                                        .first
                                                        .createdAt,
                                                  ),
                                                if (containsFirstUnread)
                                                  KeyedSubtree(
                                                    key: unreadMarkerKey,
                                                    child:
                                                        buildUnreadMessagesMarker(),
                                                  ),
                                                AnimatedContainer(
                                                  duration: const Duration(
                                                    milliseconds: 300,
                                                  ),
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: highlighted
                                                        ? AppColors.primary
                                                              .withValues(
                                                                alpha: 0.14,
                                                              )
                                                        : Colors.transparent,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                  ),
                                                  child:
                                                      timelineItem.isPhotoAlbum
                                                      ? buildPhotoAlbumBubble(
                                                          timelineItem.messages,
                                                          isMine,
                                                        )
                                                      : buildMessageBubble(
                                                          message,
                                                          isMine,
                                                        ),
                                                ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                  if (showingCachedMessages)
                                    Positioned(
                                      top: 8,
                                      left: 16,
                                      right: 16,
                                      child: Material(
                                        color: colors.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(8),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                          child: Text(
                                            context.tr(
                                              'no_internet_connection',
                                            ),
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: colors.onSurface,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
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
                                  colors:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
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
                        buildFloatingDateBadge(),
                        buildScrollDownButton(inputOverlayPadding - 10),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: _MeasureSize(
                            onChange: (size) {
                              if (!mounted ||
                                  (inputAreaHeight - size.height).abs() < 0.5) {
                                return;
                              }
                              setState(() => inputAreaHeight = size.height);
                            },
                            child: buildInputArea(),
                          ),
                        ),
                        buildForwardModal(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatTimelineItem {
  final List<MessageModel> messages;
  final String? mediaBatchId;

  _ChatTimelineItem({required this.messages, this.mediaBatchId});

  bool get isPhotoAlbum => mediaBatchId != null && messages.length > 1;
}

class _PendingMediaUpload {
  final String id;
  final String path;
  final bool isVideo;
  final String caption;
  final double aspectRatio;
  int totalBytes;
  int sentBytes = 0;
  bool prepared = false;

  _PendingMediaUpload({
    required this.id,
    required this.path,
    required this.isVideo,
    required this.caption,
    required this.totalBytes,
    required this.aspectRatio,
  });
}

class _MeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onChange;

  const _MeasureSize({required this.onChange, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _MeasureSizeRenderObject(onChange);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _MeasureSizeRenderObject renderObject,
  ) {
    renderObject.onChange = onChange;
  }
}

class _MeasureSizeRenderObject extends RenderProxyBox {
  _MeasureSizeRenderObject(this.onChange);

  ValueChanged<Size> onChange;
  Size? previousSize;

  @override
  void performLayout() {
    super.performLayout();
    if (size == previousSize) return;

    previousSize = size;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChange(size));
  }
}

class SwipeMessageReply extends StatefulWidget {
  final Widget child;
  final VoidCallback onReply;
  final ValueChanged<double> onBackDragUpdate;
  final ValueChanged<double> onBackDragEnd;

  const SwipeMessageReply({
    super.key,
    required this.child,
    required this.onReply,
    required this.onBackDragUpdate,
    required this.onBackDragEnd,
  });

  @override
  State<SwipeMessageReply> createState() => _SwipeMessageReplyState();
}

class _SwipeMessageReplyState extends State<SwipeMessageReply> {
  static const double replyThreshold = 46;
  static const double maxReplyOffset = 72;
  static const double directionLockDistance = 10;
  static const double horizontalDominanceRatio = 2.4;

  double offset = 0;
  bool dragging = false;
  bool thresholdFeedbackSent = false;
  int direction = 0;
  int? activePointer;
  Offset? pointerStart;
  Offset? lastPointerPosition;
  DateTime? lastPointerTime;
  double horizontalVelocity = 0;

  void handlePointerDown(PointerDownEvent event) {
    if (activePointer != null) return;
    activePointer = event.pointer;
    pointerStart = event.position;
    lastPointerPosition = event.position;
    lastPointerTime = DateTime.now();
    horizontalVelocity = 0;
    direction = 0;
  }

  void handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != activePointer || pointerStart == null) return;

    final totalDelta = event.position - pointerStart!;
    final horizontalDistance = totalDelta.dx.abs();
    final verticalDistance = totalDelta.dy.abs();

    if (direction == 0) {
      if (totalDelta.distance < directionLockDistance) return;

      if (horizontalDistance < verticalDistance * horizontalDominanceRatio) {
        direction = 2;
        return;
      }

      direction = totalDelta.dx < 0 ? -1 : 1;
    }

    if (direction == 2) return;

    final now = DateTime.now();
    final previousPosition = lastPointerPosition ?? event.position;
    final previousTime = lastPointerTime ?? now;
    final elapsedMicros = now.difference(previousTime).inMicroseconds;
    final delta = direction == 0
        ? totalDelta.dx
        : event.position.dx - previousPosition.dx;
    if (elapsedMicros > 0) {
      horizontalVelocity = delta / (elapsedMicros / 1000000);
    }
    lastPointerPosition = event.position;
    lastPointerTime = now;

    if (direction > 0) {
      widget.onBackDragUpdate(delta);
      return;
    }

    final nextOffset = (offset + delta).clamp(-maxReplyOffset, 0.0);
    final reachedThreshold = nextOffset.abs() >= replyThreshold;
    if (reachedThreshold && !thresholdFeedbackSent) {
      thresholdFeedbackSent = true;
      HapticFeedback.lightImpact();
    } else if (!reachedThreshold) {
      thresholdFeedbackSent = false;
    }

    setState(() {
      dragging = true;
      offset = nextOffset;
    });
  }

  void handlePointerEnd(PointerEvent event) {
    if (event.pointer != activePointer) return;

    if (direction == 1) {
      widget.onBackDragEnd(horizontalVelocity);
    } else if (direction == -1 && offset.abs() >= replyThreshold) {
      widget.onReply();
    }

    resetDrag();
  }

  void resetDrag() {
    activePointer = null;
    pointerStart = null;
    lastPointerPosition = null;
    lastPointerTime = null;
    horizontalVelocity = 0;
    direction = 0;

    if (!mounted) return;
    setState(() {
      dragging = false;
      offset = 0;
      thresholdFeedbackSent = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final progress = (offset.abs() / replyThreshold).clamp(0.0, 1.0);
    final colors = Theme.of(context).colorScheme;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: handlePointerDown,
      onPointerMove: handlePointerMove,
      onPointerUp: handlePointerEnd,
      onPointerCancel: handlePointerEnd,
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Positioned(
            right: 10,
            child: Opacity(
              opacity: progress,
              child: Transform.scale(
                scale: 0.72 + progress * 0.28,
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.reply_rounded,
                    color: colors.primary,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
          AnimatedContainer(
            duration: dragging
                ? Duration.zero
                : const Duration(milliseconds: 210),
            curve: Curves.easeOutBack,
            transform: Matrix4.translationValues(offset, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}
