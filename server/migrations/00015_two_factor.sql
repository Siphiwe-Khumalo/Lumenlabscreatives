-- +goose Up
-- Optional authenticator-app (TOTP) two-factor sign-in. The secret is stored encrypted
-- (AES-256-GCM, key derived from the server pepper); recovery codes are stored hashed.
CREATE TABLE totp_credentials (
    account_id   uuid PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    secret_enc   bytea NOT NULL,
    enabled_at   timestamptz,           -- NULL while setup is pending confirmation
    last_step    bigint NOT NULL DEFAULT 0, -- last accepted 30 s step: a code works once
    created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE totp_recovery_codes (
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    code_hash  bytea NOT NULL,
    used_at    timestamptz,
    PRIMARY KEY (account_id, code_hash)
);

-- +goose Down
DROP TABLE totp_recovery_codes;
DROP TABLE totp_credentials;
