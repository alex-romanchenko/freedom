class ReplyMessageEnvelope {
  final String name;
  final String preview;
  final String body;
  final String? messageId;
  final String? createdAtMs;

  const ReplyMessageEnvelope({
    required this.name,
    required this.preview,
    required this.body,
    this.messageId,
    this.createdAtMs,
  });
}

final RegExp _replyMarkerWithBody = RegExp(
  r'\s+\[\[reply:(\d+):(\d+)\]\]\r?\n',
);

ReplyMessageEnvelope? parseReplyMessageEnvelope(String value) {
  if (!value.startsWith('Reply to ')) return null;

  final markers = _replyMarkerWithBody.allMatches(value).toList();
  String header;
  String body;
  RegExpMatch? marker;

  if (markers.isNotEmpty) {
    // Older builds could embed an entire reply envelope inside a new reply.
    // The last marker is the outer message marker; earlier markers belong to
    // the quoted message and must never leak into the visible body.
    marker = markers.last;
    header = value.substring(0, marker.start).trimRight();
    body = value.substring(marker.end);
  } else {
    final lineBreak = value.indexOf('\n');
    if (lineBreak < 0) return null;
    header = value.substring(0, lineBreak).trimRight();
    body = value.substring(lineBreak + 1);
  }

  final withoutPrefix = header.substring('Reply to '.length);
  final colonIndex = withoutPrefix.indexOf(':');
  if (colonIndex < 0) return null;

  return ReplyMessageEnvelope(
    name: withoutPrefix.substring(0, colonIndex),
    preview: withoutPrefix.substring(colonIndex + 1).trim(),
    body: body,
    messageId: marker?.group(1),
    createdAtMs: marker?.group(2),
  );
}

String visibleMessageBody(String value) {
  var visible = value.trim();

  // Unwrap a few levels defensively. New messages contain only one envelope,
  // but this also repairs previews produced by older nested-reply builds.
  for (var depth = 0; depth < 6; depth++) {
    final reply = parseReplyMessageEnvelope(visible);
    if (reply != null) {
      visible = reply.body.trim();
      continue;
    }

    if (visible.startsWith('FORWARDED|')) {
      final parts = visible.split('|');
      if (parts.length > 2) {
        visible = parts.sublist(2).join('|').trim();
        continue;
      }
    }
    break;
  }

  return _removeTruncatedReplyMarker(visible);
}

String visibleReplyPreview(String value) {
  return _removeTruncatedReplyMarker(visibleMessageBody(value));
}

String _removeTruncatedReplyMarker(String value) {
  return value
      .replaceFirst(RegExp(r'\s*\[\[(?:r(?:e(?:p(?:l(?:y)?)?)?)?)?$'), '')
      .trim();
}
