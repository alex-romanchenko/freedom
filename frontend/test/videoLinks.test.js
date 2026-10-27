import test from 'node:test';
import assert from 'node:assert/strict';
import { firstVideoLink, isShortVideoLink } from '../src/utils/videoLinks.js';

test('recognizes pasted watch URLs with surrounding text', () => {
  assert.equal(firstVideoLink('Look: https://www.youtube.com/watch?v=dQw4w9WgXcQ.'), 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
});
test('uses first supported video, skipping unrelated and incomplete links', () => {
  assert.equal(firstVideoLink('https://example.com https://youtu.be/bad https://vimeo.com/123456'), 'https://vimeo.com/123456');
  assert.equal(firstVideoLink('https://youtube.com/watch?v='), '');
});
test('detects Shorts separately from regular landscape previews', () => {
  const short = 'https://youtube.com/shorts/dQw4w9WgXcQ?si=tracking';
  assert.equal(firstVideoLink(short), short);
  assert.equal(isShortVideoLink(short), true);
  assert.equal(isShortVideoLink('https://youtu.be/dQw4w9WgXcQ'), false);
  assert.equal(isShortVideoLink(''), false);
});
test('does not preview lookalike hosts or URLs with credentials', () => {
  assert.equal(firstVideoLink('https://youtube.com.evil.org/watch?v=dQw4w9WgXcQ'), '');
  assert.equal(firstVideoLink('https://someone@youtube.com/watch?v=dQw4w9WgXcQ'), '');
});
