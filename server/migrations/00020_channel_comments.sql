-- +goose Up
-- Comments under channel posts (community channels). Visible to the channel's members;
-- commenters can delete their own, channel admins/moderators any.
CREATE TABLE channel_comments (
    id              uuid PRIMARY KEY,
    conversation_id uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    seq             bigint NOT NULL,
    author_id       uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    body            text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 1000),
    created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX channel_comments_post ON channel_comments (conversation_id, seq, created_at);

-- +goose Down
DROP TABLE channel_comments;
