-- +goose Up
-- The built-in "Pingo ✓" account, used for official statuses everyone sees.
-- No username, email or password: nobody can sign in as it or message it
-- ("pingo*" usernames are already reserved in identity/username.go).
INSERT INTO accounts (id, display_name, bio, avatar)
VALUES ('01900000-0000-7000-8000-0000000000a1', 'Pingo', 'Official Pingo account', 'preset:pingo-1')
ON CONFLICT (id) DO NOTHING;

-- +goose Down
DELETE FROM accounts WHERE id = '01900000-0000-7000-8000-0000000000a1';
