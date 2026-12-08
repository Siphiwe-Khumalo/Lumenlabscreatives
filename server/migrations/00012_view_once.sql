-- +goose Up
-- View-once messages: content is only returned by an explicit "open" (once per recipient),
-- never in history/realtime; erased when every recipient has opened it or after 14 days.
ALTER TABLE messages ADD COLUMN view_once boolean NOT NULL DEFAULT false;
CREATE TABLE message_views (
    conversation_id uuid NOT NULL,
    seq             bigint NOT NULL,
    account_id      uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    viewed_at       timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (conversation_id, seq, account_id),
    FOREIGN KEY (conversation_id, seq) REFERENCES messages(conversation_id, seq) ON DELETE CASCADE
);
CREATE INDEX messages_view_once ON messages (created_at) WHERE view_once AND deleted_at IS NULL;

-- +goose Down
DROP TABLE message_views;
ALTER TABLE messages DROP COLUMN view_once;
