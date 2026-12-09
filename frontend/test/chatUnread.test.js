import assert from 'node:assert/strict';
import test from 'node:test';
import { countUnreadBelow, initialUnreadMessages } from '../src/utils/chatUnread.js';

test('a short chat has no unread messages below the composer without scrolling', () => {
  const rows = [{ getBoundingClientRect: () => ({ bottom: 270 }) }];
  assert.equal(countUnreadBelow(rows, 0, 680, false), 0);
});

test('messages behind the composer and missing rows still count as unread', () => {
  const rows = [270, 720].map((bottom) => ({ getBoundingClientRect: () => ({ bottom }) }));
  assert.equal(countUnreadBelow(rows, 1, 680, false), 2);
  assert.equal(countUnreadBelow(rows, 1, 680, true), 1);
});

test('scrolling a long unread history measures only a few rows per frame', () => {
  let measurements = 0;
  const rows = Array.from({ length: 1024 }, (_, index) => ({
    getBoundingClientRect: () => {
      measurements += 1;
      return { bottom: index * 40 };
    },
  }));
  assert.equal(countUnreadBelow(rows, 0, 3000, false), 948);
  assert.ok(measurements <= 11);
});

test('the server unread flag takes priority over stale counts', () => {
  const messages = [{ id: 1, is_unread: false }, { id: 2, is_unread: true }];
  assert.deepEqual(initialUnreadMessages(messages, 7, 0), [messages[1]]);
});

test('with an older server, sent messages are never used as the unread boundary', () => {
  const messages = [{ id: 1, sender_id: 8 }, { id: 2, sender_id: 7 }];
  assert.deepEqual(initialUnreadMessages(messages, 7, 1), [messages[0]]);
});
