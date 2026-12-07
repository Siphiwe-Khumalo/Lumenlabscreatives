-- +goose Up
-- Phase 4A (status) and 4B (media quality) on the interim plain-v0 build.
-- See docs/ARCHITECTURAL_DECISIONS.md ADR-024 and ADR-027.

-- ---------- Media quality (ADR-024) ----------
ALTER TABLE attachments
    ALTER COLUMN conversation_id DROP NOT NULL,
    DROP CONSTRAINT attachments_kind_check,
    ADD CONSTRAINT attachments_kind_check CHECK (kind IN ('image','file','voice','video')),
    DROP CONSTRAINT attachments_purpose_check,
    ADD CONSTRAINT attachments_purpose_check CHECK (purpose IN ('message','avatar','status')),
    -- Status media belongs to no conversation; everything else to exactly one.
    ADD CONSTRAINT attachments_scope_check CHECK ((purpose = 'status') = (conversation_id IS NULL)),
    -- 'hd': storage_key is the HD delivery copy. 'original': the sender asked for original
    -- quality; the original is original_key, or storage_key itself when they are identical.
    ADD COLUMN quality text NOT NULL DEFAULT 'hd' CHECK (quality IN ('hd','original')),
    ADD COLUMN original_key text UNIQUE,
    ADD COLUMN original_mime text,
    ADD COLUMN original_size bigint CHECK (original_size IS NULL OR original_size > 0),
    ADD COLUMN low_key text UNIQUE,      -- ≤ 480p H.264 rendition for slow networks (video)
    ADD COLUMN low_size bigint,
    ADD COLUMN codec text CHECK (codec IS NULL OR char_length(codec) <= 8),
    ADD COLUMN status_id uuid,           -- set when a status uses it
    ADD CONSTRAINT attachments_original_check CHECK ((original_key IS NULL) = (original_mime IS NULL));

-- Resumable uploads: bytes are appended to a private staging file until complete.
CREATE TABLE upload_sessions (
    id              uuid PRIMARY KEY,
    account_id      uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    conversation_id uuid REFERENCES conversations(id) ON DELETE CASCADE,
    kind            text NOT NULL CHECK (kind IN ('image','file','voice','video')),
    purpose         text NOT NULL CHECK (purpose IN ('message','avatar','status')),
    quality         text NOT NULL CHECK (quality IN ('hd','original')),
    filename        text CHECK (filename IS NULL OR char_length(filename) <= 255),
    duration_ms     integer CHECK (duration_ms IS NULL OR duration_ms > 0),
    size_bytes      bigint NOT NULL CHECK (size_bytes > 0),
    received_bytes  bigint NOT NULL DEFAULT 0 CHECK (received_bytes >= 0 AND received_bytes <= size_bytes),
    attachment_id   uuid REFERENCES attachments(id) ON DELETE SET NULL,  -- set once completed
    created_at      timestamptz NOT NULL DEFAULT now(),
    expires_at      timestamptz NOT NULL,
    CHECK ((purpose = 'status') = (conversation_id IS NULL))
);
CREATE INDEX upload_sessions_expiry ON upload_sessions(expires_at);

-- ---------- Status (Phase 4A) ----------
-- Interim: text and captions are server-readable (plain-v0), like messages; the app labels
-- them as not end-to-end encrypted. Encrypted statuses follow ADR-018 in Phase 5.
CREATE TABLE statuses (
    id            uuid PRIMARY KEY,
    author_id     uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    client_id     uuid NOT NULL,                       -- idempotent posting
    kind          text NOT NULL CHECK (kind IN ('text','image','video')),
    audience      text NOT NULL CHECK (audience IN ('contacts','only','except','public')),
    body          text CHECK (body IS NULL OR char_length(body) BETWEEN 1 AND 700),
    background    smallint CHECK (background IS NULL OR background BETWEEN 0 AND 15),
    attachment_id uuid REFERENCES attachments(id),
    created_at    timestamptz NOT NULL DEFAULT now(),
    expires_at    timestamptz NOT NULL,
    deleted_at    timestamptz,
    UNIQUE (author_id, client_id),
    CHECK (expires_at > created_at AND expires_at <= created_at + interval '24 hours'),
    CHECK ((kind = 'text') = (attachment_id IS NULL)),
    CHECK (kind <> 'text' OR body IS NOT NULL)
);
CREATE INDEX statuses_author_live ON statuses(author_id, created_at) WHERE deleted_at IS NULL;
CREATE INDEX statuses_expiry ON statuses(expires_at);

-- Resolved audience, snapshotted when posting (contacts/only/except). Public statuses have none.
CREATE TABLE status_audience (
    status_id  uuid NOT NULL REFERENCES statuses(id) ON DELETE CASCADE,
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    PRIMARY KEY (status_id, account_id)
);
CREATE INDEX status_audience_by_viewer ON status_audience(account_id);

CREATE TABLE status_views (
    status_id  uuid NOT NULL REFERENCES statuses(id) ON DELETE CASCADE,
    viewer_id  uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    viewed_at  timestamptz NOT NULL DEFAULT now(),
    reaction   text CHECK (reaction IS NULL OR char_length(reaction) <= 16),
    PRIMARY KEY (status_id, viewer_id)
);

CREATE TABLE status_mutes (
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    muted_id   uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (account_id, muted_id),
    CHECK (account_id <> muted_id)
);

CREATE TABLE status_settings (
    account_id       uuid PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    default_audience text NOT NULL DEFAULT 'contacts' CHECK (default_audience IN ('contacts','only','except','public')),
    updated_at       timestamptz NOT NULL DEFAULT now()
);

-- "Only share with…" and "My contacts except…" lists.
CREATE TABLE status_list_members (
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    list       text NOT NULL CHECK (list IN ('only','except')),
    member_id  uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    PRIMARY KEY (account_id, list, member_id),
    CHECK (account_id <> member_id)
);

-- +goose Down
DROP TABLE status_list_members, status_settings, status_mutes, status_views, status_audience, statuses, upload_sessions;
DELETE FROM attachments WHERE purpose = 'status' OR kind = 'video';
ALTER TABLE attachments
    DROP CONSTRAINT attachments_original_check,
    DROP COLUMN status_id, DROP COLUMN codec, DROP COLUMN low_size, DROP COLUMN low_key,
    DROP COLUMN original_size, DROP COLUMN original_mime, DROP COLUMN original_key, DROP COLUMN quality,
    DROP CONSTRAINT attachments_scope_check,
    DROP CONSTRAINT attachments_purpose_check,
    ADD CONSTRAINT attachments_purpose_check CHECK (purpose IN ('message','avatar')),
    DROP CONSTRAINT attachments_kind_check,
    ADD CONSTRAINT attachments_kind_check CHECK (kind IN ('image','file','voice')),
    ALTER COLUMN conversation_id SET NOT NULL;
