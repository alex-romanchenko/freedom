const pool = require('../db');

async function pendingMessageRequests(userId, conversationId = null) {
  const result = await pool.query(
    `SELECT c.id
       FROM message_request_pairs r
       JOIN conversations c ON c.user_one_id = r.user_low AND c.user_two_id = r.user_high
      WHERE r.pending_recipient_id = $1 AND ($2::integer IS NULL OR c.id = $2)`,
    [userId, conversationId]
  );
  return result.rows.map(({ id }) => String(id));
}

async function resolveMessageRequest(conversationId, userId, action) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const { rows: [chat] } = await client.query(
      `SELECT user_one_id, user_two_id FROM conversations
        WHERE id = $1 AND NOT is_group AND user_one_id <> user_two_id
          AND $2 IN (user_one_id, user_two_id) FOR UPDATE`,
      [conversationId, userId]
    );
    if (!chat) {
      await client.query('ROLLBACK');
      return null;
    }
    const { rowCount } = await client.query(
      `UPDATE message_request_pairs SET pending_recipient_id = NULL
        WHERE user_low = $1 AND user_high = $2 AND pending_recipient_id = $3`,
      [chat.user_one_id, chat.user_two_id, userId]
    );
    if (!rowCount) {
      await client.query('ROLLBACK');
      return null;
    }
    const otherId = Number(chat.user_one_id) === Number(userId)
      ? chat.user_two_id : chat.user_one_id;
    if (action === 'block') {
      await client.query(
        'INSERT INTO user_blocks (blocker_id, blocked_id) VALUES ($1, $2) ON CONFLICT DO NOTHING',
        [userId, otherId]
      );
      await client.query(
        `DELETE FROM follows WHERE (follower_id = $1 AND following_id = $2)
          OR (following_id = $1 AND follower_id = $2)`,
        [userId, otherId]
      );
      await client.query(
        `UPDATE messages SET is_deleted = true, deleted_at = NOW(), text = ''
          WHERE conversation_id = $1 AND sender_id = $2 AND NOT is_deleted`,
        [conversationId, otherId]
      );
    }
    await client.query('COMMIT');
    return otherId;
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  } finally {
    client.release();
  }
}

module.exports = { pendingMessageRequests, resolveMessageRequest };
