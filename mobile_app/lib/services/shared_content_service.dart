import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:share_handler/share_handler.dart';

class PendingSharedAttachment {
  final String path;
  final String type;

  const PendingSharedAttachment({required this.path, required this.type});
}

class PendingSharedContent {
  final List<PendingSharedAttachment> attachments;
  final String? text;

  const PendingSharedContent({required this.attachments, this.text});

  bool get hasContent =>
      attachments.isNotEmpty || (text?.trim().isNotEmpty ?? false);
}

class SharedContentService extends ChangeNotifier {
  SharedContentService._();

  static final instance = SharedContentService._();

  StreamSubscription<SharedMedia>? _subscription;
  PendingSharedContent? _pending;
  bool _initialized = false;

  PendingSharedContent? get pending => _pending;
  bool get hasPendingContent => _pending?.hasContent ?? false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    final handler = ShareHandlerPlatform.instance;
    final initial = await handler.getInitialSharedMedia();
    _setSharedMedia(initial);
    _subscription = handler.sharedMediaStream.listen(_setSharedMedia);
  }

  PendingSharedContent? take() {
    final result = _pending;
    _pending = null;
    notifyListeners();
    return result;
  }

  void _setSharedMedia(SharedMedia? media) {
    if (media == null) return;

    final attachments = <PendingSharedAttachment>[];
    for (final attachment in media.attachments ?? const []) {
      final path = attachment?.path;
      if (path == null || path.isEmpty) continue;
      attachments.add(
        PendingSharedAttachment(
          path: path,
          type: attachment?.type.toString() ?? '',
        ),
      );
    }

    final content = media.content?.trim();
    final pending = PendingSharedContent(
      attachments: attachments,
      text: content == null || content.isEmpty ? null : content,
    );
    if (!pending.hasContent) return;

    _pending = pending;
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
