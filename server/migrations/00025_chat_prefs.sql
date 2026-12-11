-- +goose Up
-- Per-person chat settings (long-press a chat): pin, mute notifications, mark as unread,
-- and "delete chat" (clears your copy; the chat comes back when a new message arrives).
ALTER TABLE conversation_members
    ADD COLUMN pinned_at     timestamptz,
    ADD COLUMN muted_until   timestamptz,           -- 'infinity' = muted until turned off
    ADD COLUMN marked_unread boolean NOT NULL DEFAULT false,
    ADD COLUMN cleared       boolean NOT NULL DEFAULT false; -- history cleared via joined_seq

-- +goose Down
ALTER TABLE conversation_members DROP COLUMN pinned_at, DROP COLUMN muted_until, DROP COLUMN marked_unread, DROP COLUMN cleared;
