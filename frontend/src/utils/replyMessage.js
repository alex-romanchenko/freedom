// Older messages use single brackets; newer ones use double brackets.
const REPLY_MARKER = /\s*\[{1,2}reply:(\d+):(\d+)\]{1,2}/g;

export function parseReplyMessage(messageText) {
  if (!messageText?.startsWith('Reply to ')) return null;
  const newline = messageText.indexOf('\n');
  const header = newline === -1 ? messageText : messageText.slice(0, newline);
  const marker = [...header.matchAll(REPLY_MARKER)].at(-1);
  const visibleHeader = header.replace(REPLY_MARKER, '').slice('Reply to '.length);
  const colon = visibleHeader.indexOf(':');
  if (colon === -1) return null;
  return {
    name: visibleHeader.slice(0, colon),
    preview: visibleHeader.slice(colon + 1).trim(),
    text: newline === -1 ? '' : messageText.slice(newline + 1),
    messageId: marker?.[1] || null,
    createdAtMs: marker?.[2] || null,
  };
}

export function getReplyMessagePreview(text) {
  const reply = parseReplyMessage(text);
  return reply ? reply.text : text;
}
