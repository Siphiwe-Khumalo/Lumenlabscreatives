-- +goose Up
-- Phase 4C: communities. Each channel is a conversation (kind 'channel') so channels reuse the
-- messaging engine (real-time, replies, reactions, edits, media, receipts).
-- Interim (ADR-028): channel messages are plain-v0 like all messages today; public channels
-- stay server-readable by design (ADR-012), private ones move to MLS in Phase 5.

ALTER TABLE conversations
    DROP CONSTRAINT conversations_kind_check,
    ADD CONSTRAINT conversations_kind_check CHECK (kind IN ('direct','group','channel')),
    ADD COLUMN post_policy text NOT NULL DEFAULT 'everyone' CHECK (post_policy IN ('everyone','admins'));

CREATE TABLE communities (
    id            uuid PRIMARY KEY,
    handle        text NOT NULL UNIQUE CHECK (handle ~ '^[a-z0-9_]{3,30}$'),
    name          text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 60),
    description   text NOT NULL DEFAULT '' CHECK (char_length(description) <= 500),
    visibility    text NOT NULL CHECK (visibility IN ('public','private')),
    join_mode     text NOT NULL CHECK (join_mode IN ('open','request','invite')),
    avatar_attachment_id uuid REFERENCES attachments(id) ON DELETE SET NULL,
    created_by    uuid REFERENCES accounts(id) ON DELETE SET NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    CHECK (visibility = 'public' OR join_mode <> 'open')   -- private communities are never open
);
CREATE INDEX communities_search ON communities (lower(name)) WHERE visibility = 'public';

CREATE TABLE community_members (
    community_id uuid NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    account_id   uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    role         text NOT NULL DEFAULT 'member' CHECK (role IN ('owner','admin','moderator','member')),
    state        text NOT NULL CHECK (state IN ('active','requested','left','removed','banned')),
    joined_at    timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (community_id, account_id)
);
CREATE INDEX community_members_by_account ON community_members(account_id) WHERE state = 'active';
CREATE UNIQUE INDEX community_one_owner ON community_members(community_id) WHERE role = 'owner' AND state = 'active';

CREATE TABLE community_channels (
    conversation_id uuid PRIMARY KEY REFERENCES conversations(id) ON DELETE CASCADE,
    community_id    uuid NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    name            text NOT NULL CHECK (name ~ '^[a-z0-9-]{1,32}$'),
    kind            text NOT NULL CHECK (kind IN ('text','announcement')),
    position        int NOT NULL DEFAULT 0,
    UNIQUE (community_id, name)
);

CREATE TABLE community_invites (
    code         text PRIMARY KEY,                 -- random, unguessable
    community_id uuid NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    created_by   uuid REFERENCES accounts(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    expires_at   timestamptz NOT NULL,
    revoked_at   timestamptz
);

CREATE TABLE community_reports (
    id           uuid PRIMARY KEY,
    community_id uuid NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    reporter_id  uuid REFERENCES accounts(id) ON DELETE SET NULL,
    target_kind  text NOT NULL CHECK (target_kind IN ('message','member')),
    target_account_id uuid REFERENCES accounts(id) ON DELETE SET NULL,
    conversation_id uuid,
    seq          bigint,
    reason       text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 500),
    state        text NOT NULL DEFAULT 'open' CHECK (state IN ('open','actioned','dismissed')),
    resolved_by  uuid REFERENCES accounts(id) ON DELETE SET NULL,
    created_at   timestamptz NOT NULL DEFAULT now(),
    resolved_at  timestamptz
);
CREATE INDEX community_reports_queue ON community_reports(community_id, created_at) WHERE state = 'open';

-- Moderation audit (who did what to whom; never message content).
CREATE TABLE community_audit (
    id           bigserial PRIMARY KEY,
    community_id uuid NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    actor_id     uuid REFERENCES accounts(id) ON DELETE SET NULL,
    action       text NOT NULL,
    target_id    uuid,
    at           timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE attachments
    DROP CONSTRAINT attachments_purpose_check,
    ADD CONSTRAINT attachments_purpose_check CHECK (purpose IN ('message','avatar','status','community')),
    DROP CONSTRAINT attachments_scope_check,
    ADD CONSTRAINT attachments_scope_check CHECK ((purpose IN ('status','community')) = (conversation_id IS NULL));
ALTER TABLE upload_sessions DROP CONSTRAINT upload_sessions_purpose_check,
    ADD CONSTRAINT upload_sessions_purpose_check CHECK (purpose IN ('message','avatar','status','community')),
    DROP CONSTRAINT upload_sessions_check1,
    ADD CONSTRAINT upload_sessions_scope_check CHECK ((purpose IN ('status','community')) = (conversation_id IS NULL));

-- +goose Down
DELETE FROM conversations WHERE kind = 'channel';
DROP TABLE community_audit, community_reports, community_invites, community_channels, community_members, communities;
DELETE FROM attachments WHERE purpose = 'community';
ALTER TABLE attachments
    DROP CONSTRAINT attachments_scope_check,
    ADD CONSTRAINT attachments_scope_check CHECK ((purpose = 'status') = (conversation_id IS NULL)),
    DROP CONSTRAINT attachments_purpose_check,
    ADD CONSTRAINT attachments_purpose_check CHECK (purpose IN ('message','avatar','status'));
ALTER TABLE upload_sessions DROP CONSTRAINT upload_sessions_scope_check,
    ADD CONSTRAINT upload_sessions_check1 CHECK ((purpose = 'status') = (conversation_id IS NULL)),
    DROP CONSTRAINT upload_sessions_purpose_check,
    ADD CONSTRAINT upload_sessions_purpose_check CHECK (purpose IN ('message','avatar','status'));
ALTER TABLE conversations DROP COLUMN post_policy,
    DROP CONSTRAINT conversations_kind_check,
    ADD CONSTRAINT conversations_kind_check CHECK (kind IN ('direct','group'));
