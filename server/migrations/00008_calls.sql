-- +goose Up
-- Voice/video calls: signalling state and history. Media never touches the server (WebRTC,
-- peer-to-peer or via TURN relay). Participants table is ready for group calls.
CREATE TABLE calls (
    id              uuid PRIMARY KEY,
    conversation_id uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    caller_id       uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    caller_device   uuid NOT NULL,
    video           boolean NOT NULL DEFAULT false,
    state           text NOT NULL CHECK (state IN ('ringing','active','ended')),
    outcome         text CHECK (outcome IN ('completed','missed','declined','busy','cancelled','failed')),
    created_at      timestamptz NOT NULL DEFAULT now(),
    answered_at     timestamptz,
    ended_at        timestamptz
);
CREATE INDEX calls_conv ON calls (conversation_id, created_at DESC);
CREATE INDEX calls_live ON calls (state) WHERE state <> 'ended';

CREATE TABLE call_participants (
    call_id    uuid NOT NULL REFERENCES calls(id) ON DELETE CASCADE,
    account_id uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    device_id  uuid,              -- the device that joined (one device per account per call)
    state      text NOT NULL CHECK (state IN ('invited','joined','left','declined')),
    joined_at  timestamptz,
    left_at    timestamptz,
    PRIMARY KEY (call_id, account_id)
);
CREATE INDEX call_participants_account ON call_participants (account_id, state);

-- +goose Down
DROP TABLE call_participants;
DROP TABLE calls;
