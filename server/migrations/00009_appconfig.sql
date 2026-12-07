-- +goose Up
-- Releases (independent distribution: signed APKs we host; iOS via TestFlight/App Store/ad hoc)
-- and remote feature flags.
CREATE TABLE app_releases (
    id             uuid PRIMARY KEY,
    platform       text NOT NULL CHECK (platform IN ('android','ios')),
    version        text NOT NULL CHECK (version ~ '^[0-9]+\.[0-9]+\.[0-9]+$'),
    build          int  NOT NULL CHECK (build > 0),
    min_supported  int  NOT NULL DEFAULT 1 CHECK (min_supported > 0), -- older builds must update
    mandatory      boolean NOT NULL DEFAULT false,
    notes          text NOT NULL DEFAULT '',
    url            text NOT NULL CHECK (url ~ '^(https://|itms-beta://|itms-services://)'),
    sha256         text CHECK (sha256 IS NULL OR sha256 ~ '^[0-9a-f]{64}$'), -- required for APKs
    size_bytes     bigint,
    published      boolean NOT NULL DEFAULT false,
    created_at     timestamptz NOT NULL DEFAULT now(),
    UNIQUE (platform, build),
    CHECK (platform <> 'android' OR sha256 IS NOT NULL)
);

CREATE TABLE feature_flags (
    key             text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]{1,40}$'),
    enabled         boolean NOT NULL DEFAULT false,
    platforms       text[] NOT NULL DEFAULT '{android,ios,web}',
    rollout_percent int NOT NULL DEFAULT 100 CHECK (rollout_percent BETWEEN 0 AND 100),
    min_build       int NOT NULL DEFAULT 0,
    description     text NOT NULL DEFAULT '',
    updated_at      timestamptz NOT NULL DEFAULT now()
);
INSERT INTO feature_flags (key, enabled, description) VALUES
    ('pingo_ai', false, 'Pingo AI (not built yet)'),
    ('communities', true, 'Communities and channels'),
    ('calls', true, 'Voice and video calls'),
    ('studio', true, 'Pingo Studio'),
    ('sticker_creation', true, 'Sticker maker (photo and video)'),
    ('gif_creation', true, 'GIF creation and import'),
    ('customisation', true, 'Themes, wallpapers, profile pictures'),
    ('experimental', false, 'Experimental features');

-- +goose Down
DROP TABLE feature_flags;
DROP TABLE app_releases;
