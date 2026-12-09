import assert from 'node:assert/strict';
import test from 'node:test';
import { fetchChatHistory } from '../src/utils/chatHistory.js';

function mockApi(...responses) {
  const paths = [];
  const get = async (path, { signal }) => {
    paths.push(path);
    signal?.throwIfAborted();
    const response = responses.shift();
    if (response instanceof Error) throw response;
    return { data: response };
  };
  return { paths, get };
}

test('an existing private chat loads its history in one request', async () => {
  const messages = [{ id: 1 }];
  const api = mockApi(messages);
  const result = await fetchChatHistory(api, 10, { limit: 30, privateChat: true });
  assert.deepEqual(result, { pending: false, messages });
  assert.deepEqual(api.paths, ['/messages/10']);
});

test('a known pending request does not load history', async () => {
  const api = mockApi({ pending: true });
  const result = await fetchChatHistory(api, 10, { limit: 30, privateChat: true, knownPending: true });
  assert.deepEqual(result, { pending: true, messages: [] });
  assert.deepEqual(api.paths, ['/messages/10/request']);
});

test('an empty history checks for a pending request missed by the chat list', async () => {
  const api = mockApi([], { pending: true });
  const result = await fetchChatHistory(api, 10, { limit: 30, privateChat: true });
  assert.deepEqual(result, { pending: true, messages: [] });
  assert.deepEqual(api.paths, ['/messages/10', '/messages/10/request']);
});

test('an empty group skips the private request endpoint', async () => {
  const api = mockApi([]);
  const result = await fetchChatHistory(api, 10, { limit: 30, privateChat: false });
  assert.deepEqual(result, { pending: false, messages: [] });
  assert.deepEqual(api.paths, ['/messages/10']);
});

test('empty private history still works with an older server without the request endpoint', async () => {
  const unavailable = Object.assign(new Error(), { response: { status: 404 } });
  const api = mockApi([], unavailable);
  const result = await fetchChatHistory(api, 10, { limit: 30, privateChat: true });
  assert.deepEqual(result, { pending: false, messages: [] });
});

test('an aborted history fetch stops before the fallback request', async () => {
  const controller = new AbortController();
  const paths = [];
  const api = {
    get: async (path) => {
      paths.push(path);
      controller.abort();
      return { data: [] };
    },
  };
  await assert.rejects(
    fetchChatHistory(api, 10, { limit: 30, privateChat: true, signal: controller.signal }),
    { name: 'AbortError' }
  );
  assert.deepEqual(paths, ['/messages/10']);
});
