CREATE TABLE IF NOT EXISTS user_recommendation_dismissals (
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  dismissed_user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, dismissed_user_id),
  CONSTRAINT user_recommendation_dismissals_not_self
    CHECK (user_id <> dismissed_user_id)
);

CREATE INDEX IF NOT EXISTS user_recommendation_dismissals_user_idx
  ON user_recommendation_dismissals(user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS feed_onboarding_dismissals (
  user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  tip_id VARCHAR(64) NOT NULL,
  action VARCHAR(16) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, tip_id),
  CONSTRAINT feed_onboarding_dismissals_action_check
    CHECK (action IN ('hidden', 'understood'))
);

CREATE INDEX IF NOT EXISTS feed_onboarding_dismissals_user_idx
  ON feed_onboarding_dismissals(user_id, created_at DESC);
