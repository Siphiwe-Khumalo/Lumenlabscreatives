-- +goose Up
-- Phase 3: groups, replies, reactions, edit/delete, read receipts, attachments, search.
-- See docs/ARCHITECTURAL_DECISIONS.md ADR-022.

ALTER TABLE conversations
    ADD COLUMN title text CHECK (title IS NULL OR char_length(title) BETWEEN 1 AND 80),
    ADD COLUMN avatar_attachment_id uuid,
    -- Every change to a message (new, edit, delete, reaction) takes the next rev, so clients
    -- can catch up on all changes with one cursor (changed_after_rev).
    ADD COLUMN next_rev bigint NOT NULL DEFAULT 1;

ALTER TABLE conversation_members
    -- History visibility: a member sees messages with seq >= joined_seq only.
    ADD COLUMN joined_seq bigint NOT NULL DEFAULT 1,
    -- Read receipt: highest seq the person has seen on any device. Never inferred from delivery.
    ADD COLUMN read_seq bigint NOT NULL DEFAULT 0,
    ADD COLUMN added_by uuid REFERENCES accounts(id) ON DELETE SET NULL;

CREATE TABLE attachments (
    id                  uuid PRIMARY KEY,
    conversation_id     uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    uploader_account_id uuid REFERENCES accounts(id) ON DELETE SET NULL,
    kind                text NOT NULL CHECK (kind IN ('image','file','voice')),
    purpose             text NOT NULL DEFAULT 'message' CHECK (purpose IN ('message','avatar')),
    mime                text NOT NULL,
    filename            text CHECK (filename IS NULL OR char_length(filename) BETWEEN 1 AND 128),
    size_bytes          bigint NOT NULL CHECK (size_bytes > 0),
    sha256              bytea NOT NULL,
    width               integer,
    height              integer,
    duration_ms         integer CHECK (duration_ms IS NULL OR duration_ms > 0),
    -- Bytes live in the blob store (PINGO_MEDIA_DIR), never in PostgreSQL.
    storage_key         text NOT NULL UNIQUE,
    preview_key         text UNIQUE,
    message_seq         bigint,           -- set when a message references it
    created_at          timestamptz NOT NULL DEFAULT now(),
    deleted_at          timestamptz
);
CREATE INDEX attachments_conversation ON attachments(conversation_id);

ALTER TABLE conversations ADD CONSTRAINT conversations_avatar_fk
    FOREIGN KEY (avatar_attachment_id) REFERENCES attachments(id) ON DELETE SET NULL;

ALTER TABLE messages
    ADD COLUMN rev           bigint,
    ADD COLUMN msg_type      text NOT NULL DEFAULT 'user' CHECK (msg_type IN ('user','system')),
    ADD COLUMN reply_to_seq  bigint,
    ADD COLUMN attachment_id uuid REFERENCES attachments(id) ON DELETE SET NULL,
    -- Plain text extracted from plain-v0 payloads for in-conversation search. Dropped when
    -- MLS lands: search then moves on-device (ADR-017, ADR-022).
    ADD COLUMN search_text   text,
    ADD COLUMN edited_at     timestamptz,
    ADD COLUMN deleted_at    timestamptz,
    ADD COLUMN deleted_by    uuid REFERENCES accounts(id) ON DELETE SET NULL;

UPDATE messages SET rev = seq;
UPDATE conversations SET next_rev = next_seq;
-- Messages sent before this migration are not indexed for search (development data only).
ALTER TABLE messages ALTER COLUMN rev SET NOT NULL;
CREATE UNIQUE INDEX messages_conversation_rev ON messages(conversation_id, rev);
CREATE UNIQUE INDEX messages_attachment_once ON messages(attachment_id) WHERE attachment_id IS NOT NULL;

CREATE TABLE message_reactions (
    conversation_id uuid NOT NULL,
    seq             bigint NOT NULL,
    account_id      uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    emoji           text NOT NULL CHECK (octet_length(emoji) BETWEEN 1 AND 32),
    created_at      timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (conversation_id, seq, account_id, emoji),   -- one reaction per person per emoji
    FOREIGN KEY (conversation_id, seq) REFERENCES messages(conversation_id, seq) ON DELETE CASCADE
);

-- Audit trail for edits and deletions. Records who did what and when, never content.
CREATE TABLE message_audit (
    id                bigserial PRIMARY KEY,
    conversation_id   uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    seq               bigint NOT NULL,
    action            text NOT NULL CHECK (action IN ('edit','delete')),
    actor_account_id  uuid REFERENCES accounts(id) ON DELETE SET NULL,
    sender_account_id uuid REFERENCES accounts(id) ON DELETE SET NULL,
    at                timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX message_audit_message ON message_audit(conversation_id, seq);

-- +goose Down
DROP TABLE message_audit, message_reactions;
DROP INDEX messages_attachment_once, messages_conversation_rev;
ALTER TABLE messages DROP COLUMN rev, DROP COLUMN msg_type, DROP COLUMN reply_to_seq, DROP COLUMN attachment_id,
    DROP COLUMN search_text, DROP COLUMN edited_at, DROP COLUMN deleted_at, DROP COLUMN deleted_by;
ALTER TABLE conversations DROP CONSTRAINT conversations_avatar_fk;
DROP TABLE attachments;
ALTER TABLE conversation_members DROP COLUMN joined_seq, DROP COLUMN read_seq, DROP COLUMN added_by;
ALTER TABLE conversations DROP COLUMN title, DROP COLUMN avatar_attachment_id, DROP COLUMN next_rev;
