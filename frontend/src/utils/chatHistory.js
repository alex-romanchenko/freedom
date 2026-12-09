export async function fetchChatHistory(api, id, { limit, privateChat, knownPending, signal }) {
  const config = { signal };
  const checkPending = async () => {
    try {
      const { data } = await api.get(`/messages/${id}/request`, config);
      if (typeof data?.pending !== 'boolean') throw new Error('Invalid message request status');
      return data.pending;
    } catch (error) {
      if (error.response?.status === 404 && !knownPending) return false;
      throw error;
    }
  };

  if (privateChat && knownPending && await checkPending()) {
    return { pending: true, messages: [] };
  }

  // The history endpoint filters out pending messages. An empty history can
  // mean either a pending request or a conversation with no messages yet.
  const { data: messages } = await api.get(`/messages/${id}`, { ...config, params: { limit } });
  signal?.throwIfAborted();
  const pending = privateChat && !knownPending && messages.length === 0 && await checkPending();
  return { pending, messages };
}
