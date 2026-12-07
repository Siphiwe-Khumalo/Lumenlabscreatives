-- +goose Up
-- Profile pictures: an uploaded photo (attachment purpose 'profile') or a gallery avatar preset.
-- NULL = automatic initials avatar.
ALTER TABLE accounts ADD COLUMN avatar text
    CHECK (avatar IS NULL OR avatar ~ '^(preset:[a-z]+-[0-9]{1,2}|att:[0-9a-f-]{36})$');
ALTER TABLE attachments
    DROP CONSTRAINT attachments_purpose_check,
    ADD CONSTRAINT attachments_purpose_check CHECK (purpose IN ('message','avatar','status','community','profile')),
    DROP CONSTRAINT attachments_scope_check,
    ADD CONSTRAINT attachments_scope_check CHECK ((purpose IN ('status','community','profile')) = (conversation_id IS NULL));
ALTER TABLE upload_sessions
    DROP CONSTRAINT upload_sessions_purpose_check,
    ADD CONSTRAINT upload_sessions_purpose_check CHECK (purpose IN ('message','avatar','status','community','profile')),
    DROP CONSTRAINT upload_sessions_scope_check,
    ADD CONSTRAINT upload_sessions_scope_check CHECK ((purpose IN ('status','community','profile')) = (conversation_id IS NULL));

-- +goose Down
DELETE FROM attachments WHERE purpose = 'profile';
ALTER TABLE upload_sessions
    DROP CONSTRAINT upload_sessions_scope_check,
    ADD CONSTRAINT upload_sessions_scope_check CHECK ((purpose IN ('status','community')) = (conversation_id IS NULL)),
    DROP CONSTRAINT upload_sessions_purpose_check,
    ADD CONSTRAINT upload_sessions_purpose_check CHECK (purpose IN ('message','avatar','status','community'));
ALTER TABLE attachments
    DROP CONSTRAINT attachments_scope_check,
    ADD CONSTRAINT attachments_scope_check CHECK ((purpose IN ('status','community')) = (conversation_id IS NULL)),
    DROP CONSTRAINT attachments_purpose_check,
    ADD CONSTRAINT attachments_purpose_check CHECK (purpose IN ('message','avatar','status','community'));
ALTER TABLE accounts DROP COLUMN avatar;
