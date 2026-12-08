-- +goose Up
-- Private nicknames: what *you* call someone. Only the owner ever sees them.
CREATE TABLE nicknames (
    owner_id   uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    target_id  uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    nickname   text NOT NULL CHECK (char_length(nickname) BETWEEN 1 AND 40),
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (owner_id, target_id)
);

-- +goose Down
DROP TABLE nicknames;
