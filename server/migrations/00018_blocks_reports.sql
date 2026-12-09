-- +goose Up
-- Blocking: the blocked person can't message, call or start a chat with the blocker.
CREATE TABLE blocks (
    blocker_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    blocked_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (blocker_id, blocked_id),
    CHECK (blocker_id <> blocked_id)
);
CREATE INDEX blocks_blocked ON blocks (blocked_id);

-- Reports about a person (abuse, spam…), kept for review by the Pingo team.
CREATE TABLE user_reports (
    id              uuid PRIMARY KEY,
    reporter_id     uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    target_id       uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    conversation_id uuid REFERENCES conversations(id) ON DELETE SET NULL,
    reason          text NOT NULL CHECK (reason IN ('spam','harassment','inappropriate','scam','underage','other')),
    details         text NOT NULL DEFAULT '' CHECK (char_length(details) <= 1000),
    created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX user_reports_target ON user_reports (target_id, created_at DESC);

-- +goose Down
DROP TABLE user_reports;
DROP TABLE blocks;
