-- +goose Up
-- Per-device notification key (32 random bytes made on the phone). The server seals the caller's
-- name with it (AES-256-GCM) so the push service (Google) only ever carries ciphertext (ADR-013).
ALTER TABLE push_tokens ADD COLUMN seal_key bytea CHECK (seal_key IS NULL OR octet_length(seal_key) = 32);

-- +goose Down
ALTER TABLE push_tokens DROP COLUMN seal_key;
