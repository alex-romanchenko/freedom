const pool = require('../db');

async function createUser({ username, email, password, displayName, language = 'en', termsAccepted = false }) {
  const result = await pool.query(
    `INSERT INTO users (username, email, password, display_name, language, terms_accepted_at)
     VALUES ($1, $2, $3, $4, $5, CASE WHEN $6 THEN NOW() ELSE NULL END)
     RETURNING id, username, email, display_name, language, created_at`,
    [username, email, password, displayName, language, termsAccepted]
  );

  return result.rows[0];
}

async function findUserByEmail(email) {
  const result = await pool.query(
    'SELECT * FROM users WHERE lower(email) = lower($1)',
    [email]
  );

  return result.rows[0];
}

async function findUserByUsername(username) {
  const result = await pool.query(
    `SELECT 
       id,
       username,
       email,
       password,
       display_name AS "displayName",
       avatar,
       header_image AS "headerImage",
       first_name AS "firstName",
       last_name AS "lastName",
       birth_date AS "birthDate",
       city,
       country,
       gender,
       language,
       is_verified
     FROM users
     WHERE lower(username) = lower($1)`,
    [username]
  );

  return result.rows[0];
}

async function getUserById(id) {
  const result = await pool.query(
    `SELECT
       id,
       username,
       email,
       display_name,
       avatar,
       header_image,
       first_name,
       last_name,
       birth_date,
       city,
       country,
       gender,
       language,
       created_at
     FROM users
     WHERE id = $1`,
    [id]
  );

  return result.rows[0];
}

async function updateUserProfile(userId, data) {
  const {
    username,
    displayName,
    firstName,
    lastName,
    birthDate,
    city,
    country,
    gender,
  } = data;

  const result = await pool.query(
    `UPDATE users
     SET 
       username = $1,
       display_name = $2,
       first_name = $3,
       last_name = $4,
       birth_date = $5,
       city = $6,
       country = $7,
       gender = $8
     WHERE id = $9
     RETURNING 
       id,
       username,
       email,
       display_name AS "displayName",
       avatar,
       header_image AS "headerImage",
       first_name AS "firstName",
       last_name AS "lastName",
       birth_date AS "birthDate",
       city,
       country,
       gender`,
    [
      username,
      displayName,
      firstName,
      lastName,
      birthDate || null,
      city,
      country,
      gender,
      userId,
    ]
  );

  return result.rows[0];
}

async function getUserByUsername(username) {
  const result = await pool.query(
    `SELECT 
       id,
       username,
       email,
       display_name,
       avatar,
       header_image,
       first_name,
       last_name,
       birth_date,
       city,
       country,
       gender
     FROM users
     WHERE lower(username) = lower($1)`,
    [username]
  );

  return result.rows[0];
}

async function searchUsers(query, currentUserId) {
  const result = await pool.query(
    `SELECT 
       users.id,
       users.username,
       users.display_name,
       users.avatar,
       CASE 
         WHEN follows.id IS NOT NULL THEN true
         ELSE false
       END AS is_following
     FROM users
     LEFT JOIN follows
       ON follows.following_id = users.id
      AND follows.follower_id = $2
     WHERE 
       (users.username ILIKE $1 OR users.display_name ILIKE $1)
       AND users.id <> $2
       AND NOT EXISTS (
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id = $2 AND b.blocked_id = users.id)
            OR (b.blocker_id = users.id AND b.blocked_id = $2)
       )
     ORDER BY users.username
     LIMIT 20`,
    [`%${query}%`, currentUserId]
  );

  return result.rows;
}

async function updateUserAvatar(id, avatar) {
  const result = await pool.query(
    `UPDATE users
     SET avatar = $1
     WHERE id = $2
     RETURNING id, username, email, display_name, avatar, header_image, created_at`,
    [avatar, id]
  );

  return result.rows[0];
}

async function updateUserHeaderImage(id, headerImage) {
  const result = await pool.query(
    `UPDATE users
     SET header_image = $1
     WHERE id = $2
     RETURNING id, username, email, display_name, avatar, header_image, created_at`,
    [headerImage, id]
  );

  return result.rows[0];
}

async function getUsersForFollow(currentUserId, limit = 20, sort = 'recommended') {
  const orderBy = sort === 'recent'
    ? 'candidate.created_at DESC, candidate.id DESC'
    : 'mutual_friends_count DESC, RANDOM()';

  const result = await pool.query(`
    SELECT
      candidate.id,
      candidate.username,
      candidate.display_name,
      candidate.avatar,
      candidate.created_at,
      false AS is_following,
      (
        SELECT COUNT(*)::int
        FROM follows my_connection
        JOIN follows candidate_connection
          ON candidate_connection.following_id = my_connection.following_id
         AND candidate_connection.follower_id = candidate.id
        WHERE my_connection.follower_id = $1
          AND my_connection.following_id <> candidate.id
      ) AS mutual_friends_count,
      COALESCE((
        SELECT jsonb_agg(
          jsonb_build_object(
            'id', mutual_user.id,
            'username', mutual_user.username,
            'display_name', mutual_user.display_name,
            'avatar', mutual_user.avatar
          )
          ORDER BY mutual_user.created_at DESC, mutual_user.id DESC
        )
        FROM (
          SELECT
            shared_user.id,
            shared_user.username,
            shared_user.display_name,
            shared_user.avatar,
            shared_user.created_at
          FROM follows my_connection
          JOIN follows candidate_connection
            ON candidate_connection.following_id = my_connection.following_id
           AND candidate_connection.follower_id = candidate.id
          JOIN users shared_user
            ON shared_user.id = my_connection.following_id
          WHERE my_connection.follower_id = $1
            AND my_connection.following_id <> candidate.id
          ORDER BY shared_user.created_at DESC, shared_user.id DESC
          LIMIT 3
        ) mutual_user
      ), '[]'::jsonb) AS mutual_friends
    FROM users candidate
    WHERE candidate.id <> $1
      AND NOT EXISTS (
        SELECT 1
        FROM follows existing_follow
        WHERE existing_follow.follower_id = $1
          AND existing_follow.following_id = candidate.id
      )
      AND NOT EXISTS (
        SELECT 1
        FROM user_recommendation_dismissals dismissed
        WHERE dismissed.user_id = $1
          AND dismissed.dismissed_user_id = candidate.id
      )
      AND NOT EXISTS (
        SELECT 1
        FROM user_blocks blocked
        WHERE (blocked.blocker_id = $1 AND blocked.blocked_id = candidate.id)
           OR (blocked.blocker_id = candidate.id AND blocked.blocked_id = $1)
      )
    ORDER BY ${orderBy}
    LIMIT $2
  `, [currentUserId, limit]);

  return result.rows;
}

async function dismissUserRecommendation(userId, dismissedUserId) {
  await pool.query(
    `INSERT INTO user_recommendation_dismissals (user_id, dismissed_user_id)
     VALUES ($1, $2)
     ON CONFLICT (user_id, dismissed_user_id) DO NOTHING`,
    [userId, dismissedUserId]
  );
}

async function getFeedOnboardingDismissals(userId) {
  const result = await pool.query(
    `SELECT tip_id, action
     FROM feed_onboarding_dismissals
     WHERE user_id = $1
     ORDER BY created_at`,
    [userId]
  );

  return result.rows;
}

async function dismissFeedOnboardingTip(userId, tipId, action) {
  await pool.query(
    `INSERT INTO feed_onboarding_dismissals (user_id, tip_id, action)
     VALUES ($1, $2, $3)
     ON CONFLICT (user_id, tip_id)
     DO UPDATE SET action = EXCLUDED.action, created_at = NOW()`,
    [userId, tipId, action]
  );
}

async function saveFcmToken(userId, token, platform = 'android') {
  const result = await pool.query(
    `
    INSERT INTO user_fcm_tokens (user_id, token, platform, updated_at)
    VALUES ($1, $2, $3, NOW())
    ON CONFLICT (token)
    DO UPDATE SET
      user_id = EXCLUDED.user_id,
      platform = EXCLUDED.platform,
      updated_at = NOW()
    RETURNING id, user_id, token, platform, updated_at
    `,
    [userId, token, platform]
  );

  return result.rows[0];
}

async function getFcmTokensByUserId(userId) {
  const result = await pool.query(
    `
    SELECT token
    FROM user_fcm_tokens
    WHERE user_id = $1
    `,
    [userId]
  );

  return result.rows.map((row) => row.token);
}

async function updateUserLanguage(userId, language) {
  const result = await pool.query(
    `UPDATE users
     SET language = $1
     WHERE id = $2
     RETURNING id, language`,
    [language, userId]
  );

  return result.rows[0];
}

async function deleteFcmToken(token) {
  await pool.query(
    `
    DELETE FROM user_fcm_tokens
    WHERE token = $1
    `,
    [token]
  );
}

async function savePendingCall({ callerId, receiverId, offer, withVideo }) {
  await pool.query(
    `DELETE FROM pending_calls WHERE receiver_id = $1`,
    [receiverId]
  );

  const result = await pool.query(
    `
    INSERT INTO pending_calls (caller_id, receiver_id, offer, with_video)
    VALUES ($1, $2, $3, $4)
    RETURNING *
    `,
    [callerId, receiverId, JSON.stringify(offer), withVideo]
  );

  return result.rows[0];
}

async function getPendingCall(receiverId, callerId) {
  const result = await pool.query(
    `
    SELECT *
    FROM pending_calls
    WHERE receiver_id = $1 AND caller_id = $2
    ORDER BY created_at DESC
    LIMIT 1
    `,
    [receiverId, callerId]
  );

  return result.rows[0];
}

async function deletePendingCall(receiverId, callerId) {
  await pool.query(
    `
    DELETE FROM pending_calls
    WHERE receiver_id = $1 AND caller_id = $2
    `,
    [receiverId, callerId]
  );
}

module.exports = {
  createUser,
  findUserByEmail,
  findUserByUsername,
  getUserById,
  updateUserProfile,
  updateUserLanguage,
  searchUsers,
  updateUserAvatar,
  updateUserHeaderImage,
  getUsersForFollow,
  dismissUserRecommendation,
  getFeedOnboardingDismissals,
  dismissFeedOnboardingTip,
  saveFcmToken,
  getFcmTokensByUserId,
  deleteFcmToken,
  savePendingCall,
  getPendingCall,
  deletePendingCall,
};
