-- +goose Up
-- Phase 1–2 subset of docs/DATABASE_DESIGN.md. Differences from the design doc are deliberate
-- and documented there (§ "Implementation status"): key/recovery columns are nullable until
-- E2EE and recovery land, and messages carry an explicit `envelope` marker.

CREATE TABLE accounts (
    id                uuid PRIMARY KEY,
    display_name      text NOT NULL CHECK (char_length(display_name) BETWEEN 1 AND 64),
    bio               text NOT NULL DEFAULT '' CHECK (char_length(bio) <= 160),
    status            text NOT NULL DEFAULT 'active' CHECK (status IN ('active','suspended','deleting','deleted')),
    privacy           jsonb NOT NULL DEFAULT '{}'::jsonb,
    ask_public_key    bytea,          -- populated when account signing keys land (ADR-014)
    ask_backup_ct     bytea,
    recovery_verifier bytea,          -- populated when recovery keys land (ADR-014)
    created_at        timestamptz NOT NULL DEFAULT now(),
    updated_at        timestamptz NOT NULL DEFAULT now(),
    deleted_at        timestamptz
);

CREATE TABLE usernames (
    normalized   text PRIMARY KEY CHECK (normalized ~ '^[a-z0-9_](?:[a-z0-9_]|\.(?!\.)){1,28}[a-z0-9_]$'),
    display_form text NOT NULL,
    account_id   uuid REFERENCES accounts(id) ON DELETE SET NULL,
    state        text NOT NULL CHECK (state IN ('active','held','reserved')),
    held_until   timestamptz,
    created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX usernames_one_active_per_account ON usernames(account_id) WHERE state = 'active';

CREATE TABLE password_credentials (
    account_id  uuid PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    hash        text NOT NULL,          -- PHC-format Argon2id
    pepper_ver  smallint NOT NULL,
    updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE devices (
    id                uuid PRIMARY KEY,
    account_id        uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    platform          text NOT NULL CHECK (platform IN ('ios','android','web','desktop','unknown')),
    auth_public_key   bytea,            -- device-bound refresh (ADR-015), not yet enforced
    mls_signature_key bytea,
    status            text NOT NULL DEFAULT 'active' CHECK (status IN ('active','revoked')),
    created_at        timestamptz NOT NULL DEFAULT now(),
    last_seen_at      timestamptz,
    revoked_at        timestamptz
);
CREATE INDEX devices_account_active ON devices(account_id) WHERE status = 'active';

CREATE TABLE sessions (
    id                 uuid PRIMARY KEY,
    device_id          uuid NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    access_hash        bytea NOT NULL UNIQUE,   -- SHA-256 of opaque access token
    access_expires_at  timestamptz NOT NULL,
    refresh_hash       bytea NOT NULL UNIQUE,   -- SHA-256 of opaque refresh token
    prev_refresh_hash  bytea,                   -- reuse of a rotated token revokes the session
    refresh_expires_at timestamptz NOT NULL,
    created_at         timestamptz NOT NULL DEFAULT now(),
    revoked_at         timestamptz
);
CREATE INDEX sessions_device ON sessions(device_id);
CREATE INDEX sessions_prev_refresh ON sessions(prev_refresh_hash) WHERE prev_refresh_hash IS NOT NULL;

CREATE TABLE conversations (
    id            uuid PRIMARY KEY,
    kind          text NOT NULL CHECK (kind IN ('direct','group')),
    mls_group_id  bytea UNIQUE,
    epoch         bigint NOT NULL DEFAULT 0,
    next_seq      bigint NOT NULL DEFAULT 1,
    direct_key    text UNIQUE,
    created_by    uuid REFERENCES accounts(id) ON DELETE SET NULL,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CHECK ((kind = 'direct') = (direct_key IS NOT NULL))
);

CREATE TABLE conversation_members (
    conversation_id uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    account_id      uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    role            text NOT NULL DEFAULT 'member' CHECK (role IN ('owner','admin','member')),
    state           text NOT NULL DEFAULT 'active' CHECK (state IN ('requested','active','left','removed')),
    joined_at       timestamptz NOT NULL DEFAULT now(),
    left_at         timestamptz,
    PRIMARY KEY (conversation_id, account_id)
);
CREATE INDEX conversation_members_by_account ON conversation_members(account_id) WHERE state IN ('active','requested');

-- Message payloads are opaque to the server: it never parses or logs them.
-- envelope 'plain-v0' = NOT end-to-end encrypted (pre-E2EE development builds only).
-- envelope 'mls-v1'   = MLS PrivateMessage (ADR-004), once implemented and reviewed.
CREATE TABLE messages (
    conversation_id   uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    seq               bigint NOT NULL,
    sender_account_id uuid REFERENCES accounts(id) ON DELETE SET NULL,
    sender_device_id  uuid REFERENCES devices(id) ON DELETE SET NULL,
    client_msg_id     uuid NOT NULL,
    content_type      text NOT NULL DEFAULT 'application' CHECK (content_type IN ('application','commit','proposal')),
    epoch             bigint NOT NULL DEFAULT 0,
    envelope          text NOT NULL CHECK (envelope IN ('plain-v0','mls-v1')),
    payload           bytea NOT NULL,
    size_bytes        integer NOT NULL,
    created_at        timestamptz NOT NULL DEFAULT now(),
    expires_at        timestamptz,       -- NULL until on-device history exists (server is history store for now)
    PRIMARY KEY (conversation_id, seq),
    UNIQUE (sender_device_id, client_msg_id)
);

CREATE TABLE device_cursors (
    device_id        uuid NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    conversation_id  uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    delivered_seq    bigint NOT NULL DEFAULT 0,
    joined_at_seq    bigint NOT NULL DEFAULT 0,
    updated_at       timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (device_id, conversation_id)
);
CREATE INDEX device_cursors_conv ON device_cursors(conversation_id, delivered_seq);

-- +goose Down
DROP TABLE device_cursors, messages, conversation_members, conversations, sessions, devices,
    password_credentials, usernames, accounts;
