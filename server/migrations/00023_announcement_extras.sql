-- +goose Up
-- Pictures uploaded for official announcements (public, small), and people who muted the
-- official account's notifications.
CREATE TABLE announcement_images (
    id           uuid PRIMARY KEY,
    content_type text NOT NULL CHECK (content_type IN ('image/jpeg','image/png','image/webp','image/gif')),
    data         bytea NOT NULL CHECK (octet_length(data) <= 3145728),
    created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE official_mutes (
    account_id uuid PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE announcements DROP CONSTRAINT announcements_image_url_check;
ALTER TABLE announcements ADD CONSTRAINT announcements_image_url_check
    CHECK (image_url IS NULL OR image_url ~ '^https://' OR image_url ~ '^/v1/announcements/images/[0-9a-f-]{36}$');

-- +goose Down
ALTER TABLE announcements DROP CONSTRAINT announcements_image_url_check;
ALTER TABLE announcements ADD CONSTRAINT announcements_image_url_check CHECK (image_url IS NULL OR image_url ~ '^https://');
DROP TABLE official_mutes;
DROP TABLE announcement_images;
