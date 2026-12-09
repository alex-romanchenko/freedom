BEGIN;

CREATE TABLE IF NOT EXISTS message_request_pairs (
  user_low integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  user_high integer NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  pending_recipient_id integer REFERENCES users(id) ON DELETE CASCADE,
  PRIMARY KEY (user_low, user_high),
  CHECK (user_low < user_high),
  CHECK (pending_recipient_id IN (user_low, user_high))
);

ALTER TABLE messages ADD COLUMN IF NOT EXISTS is_system_call_event boolean NOT NULL DEFAULT false;

-- Existing conversations with messages have already passed the first contact.
INSERT INTO message_request_pairs (user_low, user_high)
SELECT DISTINCT LEAST(c.user_one_id, c.user_two_id), GREATEST(c.user_one_id, c.user_two_id)
FROM conversations c
WHERE NOT c.is_group AND c.user_one_id <> c.user_two_id
  AND EXISTS (SELECT 1 FROM messages m WHERE m.conversation_id = c.id)
ON CONFLICT DO NOTHING;

INSERT INTO message_request_pairs (user_low, user_high)
SELECT f.follower_id, f.following_id FROM follows f
WHERE f.follower_id < f.following_id AND EXISTS (
  SELECT 1 FROM follows reverse_follow
  WHERE reverse_follow.follower_id = f.following_id AND reverse_follow.following_id = f.follower_id
)
ON CONFLICT DO NOTHING;

-- Remember accepted friendships even after either party unfollows.
INSERT INTO message_request_pairs (user_low, user_high)
SELECT LEAST(user_id, sender_id), GREATEST(user_id, sender_id)
FROM notifications
WHERE type = 'friend_request_accepted' AND user_id <> sender_id
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION freedom_remember_friendship() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.follower_id <> NEW.following_id AND EXISTS (
    SELECT 1 FROM follows WHERE follower_id = NEW.following_id AND following_id = NEW.follower_id
  ) THEN
    INSERT INTO message_request_pairs (user_low, user_high)
    VALUES (LEAST(NEW.follower_id, NEW.following_id), GREATEST(NEW.follower_id, NEW.following_id))
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS freedom_remember_friendship ON follows;
CREATE TRIGGER freedom_remember_friendship AFTER INSERT ON follows
FOR EACH ROW EXECUTE FUNCTION freedom_remember_friendship();

CREATE OR REPLACE FUNCTION freedom_classify_private_message() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  chat conversations%ROWTYPE;
  recipient integer;
  pending integer;
BEGIN
  SELECT * INTO chat FROM conversations WHERE id = NEW.conversation_id FOR UPDATE;
  IF chat.is_group OR chat.user_one_id IS NULL OR chat.user_two_id IS NULL
     OR chat.user_one_id = chat.user_two_id THEN
    RETURN NEW;
  END IF;
  recipient := CASE WHEN NEW.sender_id = chat.user_one_id THEN chat.user_two_id ELSE chat.user_one_id END;

  IF EXISTS (SELECT 1 FROM user_blocks WHERE
    (blocker_id = recipient AND blocked_id = NEW.sender_id) OR
    (blocker_id = NEW.sender_id AND blocked_id = recipient)
  ) THEN
    RAISE EXCEPTION 'Messaging is unavailable' USING ERRCODE = '42501';
  END IF;
  IF NEW.is_system_call_event THEN RETURN NEW; END IF;

  INSERT INTO message_request_pairs (user_low, user_high, pending_recipient_id)
  VALUES (LEAST(chat.user_one_id, chat.user_two_id), GREATEST(chat.user_one_id, chat.user_two_id),
    CASE WHEN NOT EXISTS (
      SELECT 1 FROM follows WHERE follower_id = recipient AND following_id = NEW.sender_id
    ) THEN recipient END)
  ON CONFLICT DO NOTHING;

  SELECT pending_recipient_id INTO pending FROM message_request_pairs
  WHERE user_low = LEAST(chat.user_one_id, chat.user_two_id)
    AND user_high = GREATEST(chat.user_one_id, chat.user_two_id);
  IF pending = NEW.sender_id THEN
    RAISE EXCEPTION 'Open the message request first' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS freedom_classify_private_message ON messages;
CREATE TRIGGER freedom_classify_private_message BEFORE INSERT ON messages
FOR EACH ROW EXECUTE FUNCTION freedom_classify_private_message();

COMMIT;
