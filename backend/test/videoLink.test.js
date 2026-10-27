const test = require('node:test');
const assert = require('node:assert/strict');
const { parseVideoLink } = require('../src/utils/videoLink');

test('YouTube watch, shortened, Shorts, mobile and embed URLs', () => {
  for (const url of [
    'https://youtube.com/watch?v=dQw4w9WgXcQ&si=tracking',
    'https://youtu.be/dQw4w9WgXcQ?t=10',
    'https://www.youtube.com/shorts/dQw4w9WgXcQ',
    'https://m.youtube.com/watch?v=dQw4w9WgXcQ',
    'https://youtube.com/embed/dQw4w9WgXcQ',
  ]) {
    const result = parseVideoLink(url);
    assert.equal(result.id, 'dQw4w9WgXcQ');
    assert.equal(result.url, 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
    assert.equal(result.vertical, url.includes('/shorts/'));
  }
});
test('public Vimeo link', () => {
  assert.equal(parseVideoLink('https://vimeo.com/123456').embedUrl, 'https://player.vimeo.com/video/123456');
});
test('reject unsupported URLs, malicious hosts and invalid IDs', () => {
  for (const value of ['https://localhost/video', 'http://127.0.0.1', 'file:///tmp/video',
    'https://youtube.com.evil.org/watch?v=dQw4w9WgXcQ',
    'https://youtube.com@localhost/watch?v=dQw4w9WgXcQ',
    'https://youtube.com:1234/watch?v=dQw4w9WgXcQ',
    'https://youtube.com/watch?v=bad', 'https://youtube.com/playlist?list=example',
    'https://vimeo.com/not-a-video']) assert.equal(parseVideoLink(value), null);
});
