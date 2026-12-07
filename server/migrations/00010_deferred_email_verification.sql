-- +goose Up
-- Temporary launch mode: accounts can be 'activated' (usable) while their email is still
-- unverified (account_emails.verified_at stays NULL). Email ownership is never assumed.
ALTER TABLE accounts DROP CONSTRAINT accounts_verification_check,
    ADD CONSTRAINT accounts_verification_check CHECK (verification IN ('legacy','pending','verified','activated'));

-- +goose Down
UPDATE accounts SET verification = 'legacy' WHERE verification = 'activated';
ALTER TABLE accounts DROP CONSTRAINT accounts_verification_check,
    ADD CONSTRAINT accounts_verification_check CHECK (verification IN ('legacy','pending','verified'));
