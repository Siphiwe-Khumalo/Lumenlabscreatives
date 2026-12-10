-- +goose Up
-- The official "Pingo ✓" account: announcements from the Pingo team to everyone (read-only).
-- One copy per announcement, however many users there are.
CREATE TABLE announcements (
    id            uuid PRIMARY KEY,
    title         text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    body          text NOT NULL DEFAULT '' CHECK (char_length(body) <= 2000),
    image_url     text CHECK (image_url IS NULL OR image_url ~ '^https://'),
    button_label  text CHECK (button_label IS NULL OR char_length(button_label) BETWEEN 1 AND 30),
    button_action text,
    created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX announcements_recent ON announcements (created_at DESC);

INSERT INTO announcements (id, title, body, button_label, button_action, created_at) VALUES
    ('01900000-0000-7000-8000-000000000001', 'Welcome to Pingo 👋',
     E'Chat by username: your phone number stays private.\n\nTry these:\n• Story cards at the top of Chats\n• Lock a chat with your fingerprint (⋯ → Lock chat)\n• Message yourself for notes and links\n• Pip, your AI assistant\n\nThis is the official Pingo account. We''ll share new features and tips here. Pingo will never ask for your password.',
     'Find people', 'open:new_chat', '2026-12-01T00:00:00Z');

-- +goose Down
DROP TABLE announcements;
