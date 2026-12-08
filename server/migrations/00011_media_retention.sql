-- +goose Up
-- Media retention (WhatsApp-style): chat media is kept on the server only until every member
-- has downloaded it (+ a grace period) or a maximum age; phones keep their own copies.
CREATE TABLE attachment_downloads (
    attachment_id uuid NOT NULL REFERENCES attachments(id) ON DELETE CASCADE,
    account_id    uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    downloaded_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (attachment_id, account_id)
);
ALTER TABLE attachments ADD COLUMN expired_at timestamptz; -- blob removed by retention (not a user delete)

-- +goose Down
ALTER TABLE attachments DROP COLUMN expired_at;
DROP TABLE attachment_downloads;
