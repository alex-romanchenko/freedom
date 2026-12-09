export function countUnreadBelow(rows, missingCount, visibleBottom, atBottom) {
  // At the end, even a message taller than the viewport has been reached.
  if (atBottom) return missingCount;

  let first = 0;
  let last = rows.length;
  while (first < last) {
    const middle = Math.floor((first + last) / 2);
    if (rows[middle].getBoundingClientRect().bottom <= visibleBottom + 2) {
      first = middle + 1;
    } else {
      last = middle;
    }
  }
  return rows.length - first + missingCount;
}

export function initialUnreadMessages(messages, currentUserId, unreadCount) {
  if (messages.some((message) => typeof message.is_unread === 'boolean')) {
    return messages.filter((message) => message.is_unread);
  }
  if (unreadCount <= 0) return [];
  return messages.filter((message) => String(message.sender_id) !== String(currentUserId))
    .slice(-unreadCount);
}
