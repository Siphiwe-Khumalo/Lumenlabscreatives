-- +goose Up
-- One push token per device (FCM). Tokens are secrets of the device: never logged.
CREATE TABLE push_tokens (
    device_id  uuid PRIMARY KEY REFERENCES devices(id) ON DELETE CASCADE,
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    platform   text NOT NULL CHECK (platform IN ('android','ios','web')),
    token      text NOT NULL CHECK (char_length(token) BETWEEN 20 AND 4096),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX push_tokens_account ON push_tokens (account_id);

-- +goose Down
DROP TABLE push_tokens;
