-- +goose Up
-- Group calls (mesh WebRTC, small groups): the caller can leave a group call without ending it.
ALTER TABLE calls ADD COLUMN is_group boolean NOT NULL DEFAULT false;
ALTER TABLE calls ADD COLUMN caller_left_at timestamptz;

-- Group invite links: one live code per group; admins create/revoke. Joining makes you a member.
CREATE TABLE group_invites (
    code            text PRIMARY KEY CHECK (code ~ '^[A-Za-z0-9_-]{10,32}$'),
    conversation_id uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    created_by      uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    created_at      timestamptz NOT NULL DEFAULT now(),
    revoked_at      timestamptz
);
CREATE UNIQUE INDEX group_invites_live ON group_invites (conversation_id) WHERE revoked_at IS NULL;

-- Pip (AI assistant): per-account daily request counter. Conversations with Pip are NOT stored.
CREATE TABLE ai_usage (
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    day        date NOT NULL,
    requests   int  NOT NULL DEFAULT 0,
    PRIMARY KEY (account_id, day)
);

-- Pip is built now; it still only works when the server has an Anthropic API key.
UPDATE feature_flags SET enabled = true, description = 'Pip, the AI assistant (needs ANTHROPIC_API_KEY on the server)' WHERE key = 'pingo_ai';

-- +goose Down
UPDATE feature_flags SET enabled = false, description = 'Pingo AI (not built yet)' WHERE key = 'pingo_ai';
DROP TABLE ai_usage;
DROP TABLE group_invites;
ALTER TABLE calls DROP COLUMN caller_left_at;
ALTER TABLE calls DROP COLUMN is_group;
