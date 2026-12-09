-- +goose Up
-- "What's happening": a members-only board channel in every community (card feed, comments,
-- newest first; no likes or followers). Created with new communities, or on first open.
ALTER TABLE community_channels DROP CONSTRAINT community_channels_kind_check;
ALTER TABLE community_channels ADD CONSTRAINT community_channels_kind_check CHECK (kind IN ('text','announcement','board'));

-- +goose Down
DELETE FROM conversations WHERE id IN (SELECT conversation_id FROM community_channels WHERE kind = 'board');
ALTER TABLE community_channels DROP CONSTRAINT community_channels_kind_check;
ALTER TABLE community_channels ADD CONSTRAINT community_channels_kind_check CHECK (kind IN ('text','announcement'));
