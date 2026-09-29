ALTER TABLE conversations
ADD COLUMN IF NOT EXISTS is_saved BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE conversations
DROP CONSTRAINT IF EXISTS conversations_check;

ALTER TABLE conversations
ADD CONSTRAINT conversations_check
CHECK (user_one_id <> user_two_id OR is_saved = TRUE);
