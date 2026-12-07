-- +goose Up
-- Email-based registration (replaces the planned phone/SMS OTP: zero-budget requirement).
-- Existing development accounts become 'legacy': they keep working and are asked to add and
-- verify an email address. New accounts stay 'pending' until their email is verified.
ALTER TABLE accounts
    ADD COLUMN verification text NOT NULL DEFAULT 'legacy' CHECK (verification IN ('legacy','pending','verified')),
    -- Optional, unverified, hidden by default; never used for discovery or login.
    ADD COLUMN phone text CHECK (phone IS NULL OR phone ~ '^\+[1-9][0-9]{6,14}$');

CREATE TABLE account_emails (
    account_id  uuid PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    normalized  text NOT NULL UNIQUE CHECK (char_length(normalized) BETWEEN 3 AND 254 AND normalized = lower(normalized)),
    verified_at timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now()
);

-- Single-use, expiring 6-digit codes. Only a hash is stored; at most 5 guesses per code.
CREATE TABLE email_codes (
    id          uuid PRIMARY KEY,
    account_id  uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    purpose     text NOT NULL CHECK (purpose IN ('verify','reset','change')),
    email       text NOT NULL,
    code_hash   bytea NOT NULL,
    attempts    smallint NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 5),
    created_at  timestamptz NOT NULL DEFAULT now(),
    expires_at  timestamptz NOT NULL,
    consumed_at timestamptz,
    CHECK (expires_at <= created_at + interval '30 minutes')
);
CREATE INDEX email_codes_lookup ON email_codes(email, purpose, created_at DESC);
CREATE INDEX email_codes_account ON email_codes(account_id, created_at DESC);

-- Login and security activity for the security dashboard (no IPs, tokens or passwords).
CREATE TABLE security_events (
    id         bigserial PRIMARY KEY,
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    kind       text NOT NULL,
    platform   text,
    at         timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX security_events_account ON security_events(account_id, at DESC);

-- +goose Down
DROP TABLE security_events, email_codes, account_emails;
ALTER TABLE accounts DROP COLUMN phone, DROP COLUMN verification;
