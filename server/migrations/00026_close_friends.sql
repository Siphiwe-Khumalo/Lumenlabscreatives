-- +goose Up
-- Status audience "close": your Close friends list (like Only share with, but a standing list).
ALTER TABLE statuses DROP CONSTRAINT statuses_audience_check,
    ADD CONSTRAINT statuses_audience_check CHECK (audience IN ('contacts','only','except','public','close'));
ALTER TABLE status_settings DROP CONSTRAINT status_settings_default_audience_check,
    ADD CONSTRAINT status_settings_default_audience_check CHECK (default_audience IN ('contacts','only','except','public','close'));
ALTER TABLE status_list_members DROP CONSTRAINT status_list_members_list_check,
    ADD CONSTRAINT status_list_members_list_check CHECK (list IN ('only','except','close'));

-- +goose Down
DELETE FROM status_list_members WHERE list = 'close';
UPDATE status_settings SET default_audience = 'contacts' WHERE default_audience = 'close';
DELETE FROM statuses WHERE audience = 'close';
ALTER TABLE statuses DROP CONSTRAINT statuses_audience_check,
    ADD CONSTRAINT statuses_audience_check CHECK (audience IN ('contacts','only','except','public'));
ALTER TABLE status_settings DROP CONSTRAINT status_settings_default_audience_check,
    ADD CONSTRAINT status_settings_default_audience_check CHECK (default_audience IN ('contacts','only','except','public'));
ALTER TABLE status_list_members DROP CONSTRAINT status_list_members_list_check,
    ADD CONSTRAINT status_list_members_list_check CHECK (list IN ('only','except'));
