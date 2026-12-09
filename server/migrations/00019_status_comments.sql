-- +goose Up
-- Comments on a status, visible to everyone who can see that status. The author of the status
-- can delete any comment; commenters can delete their own.
CREATE TABLE status_comments (
    id         uuid PRIMARY KEY,
    status_id  uuid NOT NULL REFERENCES statuses(id) ON DELETE CASCADE,
    author_id  uuid NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    body       text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 500),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX status_comments_status ON status_comments (status_id, created_at);

-- +goose Down
DROP TABLE status_comments;
