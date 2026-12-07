-- +goose Up
-- Pingo Studio: personal stickers, GIFs, themes and wallpapers; sticker packs; sharing into chats.
ALTER TABLE attachments
    DROP CONSTRAINT attachments_purpose_check,
    ADD CONSTRAINT attachments_purpose_check CHECK (purpose IN ('message','avatar','status','community','profile','studio')),
    DROP CONSTRAINT attachments_scope_check,
    ADD CONSTRAINT attachments_scope_check CHECK ((purpose IN ('status','community','profile','studio')) = (conversation_id IS NULL));
ALTER TABLE upload_sessions
    DROP CONSTRAINT upload_sessions_purpose_check,
    ADD CONSTRAINT upload_sessions_purpose_check CHECK (purpose IN ('message','avatar','status','community','profile','studio')),
    DROP CONSTRAINT upload_sessions_scope_check,
    ADD CONSTRAINT upload_sessions_scope_check CHECK ((purpose IN ('status','community','profile','studio')) = (conversation_id IS NULL));

CREATE TABLE studio_items (
    id               uuid PRIMARY KEY,
    owner_account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    kind             text NOT NULL CHECK (kind IN ('sticker','gif','theme','wallpaper')),
    name             text NOT NULL DEFAULT '' CHECK (char_length(name) <= 64),
    attachment_id    uuid REFERENCES attachments(id) ON DELETE SET NULL,
    data             jsonb NOT NULL DEFAULT '{}',
    favourite        boolean NOT NULL DEFAULT false,
    last_used_at     timestamptz,
    created_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX studio_items_owner ON studio_items (owner_account_id, kind, created_at DESC);
CREATE INDEX studio_items_attachment ON studio_items (attachment_id);

CREATE TABLE sticker_packs (
    id               uuid PRIMARY KEY,
    owner_account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    name             text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 48),
    icon_item_id     uuid REFERENCES studio_items(id) ON DELETE SET NULL,
    created_at       timestamptz NOT NULL DEFAULT now(),
    updated_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX sticker_packs_owner ON sticker_packs (owner_account_id, created_at);

CREATE TABLE sticker_pack_items (
    pack_id  uuid NOT NULL REFERENCES sticker_packs(id) ON DELETE CASCADE,
    item_id  uuid NOT NULL REFERENCES studio_items(id) ON DELETE CASCADE,
    position int  NOT NULL DEFAULT 0,
    PRIMARY KEY (pack_id, item_id)
);
CREATE INDEX sticker_pack_items_item ON sticker_pack_items (item_id);

-- A pack or a single creation shared into a conversation. Members of that conversation may
-- preview it (including its media) and save a copy into their own library.
CREATE TABLE studio_shares (
    id              uuid PRIMARY KEY,
    pack_id         uuid REFERENCES sticker_packs(id) ON DELETE CASCADE,
    item_id         uuid REFERENCES studio_items(id) ON DELETE CASCADE,
    conversation_id uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    shared_by       uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    created_at      timestamptz NOT NULL DEFAULT now(),
    CHECK ((pack_id IS NULL) <> (item_id IS NULL))
);
CREATE INDEX studio_shares_conv ON studio_shares (conversation_id, created_at DESC);

-- +goose Down
DROP TABLE studio_shares;
DROP TABLE sticker_pack_items;
DROP TABLE sticker_packs;
DROP TABLE studio_items;
DELETE FROM attachments WHERE purpose = 'studio';
DELETE FROM upload_sessions WHERE purpose = 'studio';
ALTER TABLE upload_sessions
    DROP CONSTRAINT upload_sessions_scope_check,
    ADD CONSTRAINT upload_sessions_scope_check CHECK ((purpose IN ('status','community','profile')) = (conversation_id IS NULL)),
    DROP CONSTRAINT upload_sessions_purpose_check,
    ADD CONSTRAINT upload_sessions_purpose_check CHECK (purpose IN ('message','avatar','status','community','profile'));
ALTER TABLE attachments
    DROP CONSTRAINT attachments_scope_check,
    ADD CONSTRAINT attachments_scope_check CHECK ((purpose IN ('status','community','profile')) = (conversation_id IS NULL)),
    DROP CONSTRAINT attachments_purpose_check,
    ADD CONSTRAINT attachments_purpose_check CHECK (purpose IN ('message','avatar','status','community','profile'));
