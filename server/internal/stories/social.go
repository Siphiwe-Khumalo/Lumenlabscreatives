package stories

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
	"pingo/server/internal/official"
)

// Comment is a comment on a status (shown to everyone who can see the status).
type Comment struct {
	ID        uuid.UUID `json:"id"`
	AuthorID  uuid.UUID `json:"author_id"`
	Name      string    `json:"name"`
	Avatar    *string   `json:"avatar,omitempty"`
	Body      string    `json:"body"`
	CreatedAt time.Time `json:"created_at"`
	CanDelete bool      `json:"can_delete"`
}

// Social is what's under a status: emoji reaction counts, my reaction and the comments.
type Social struct {
	Reactions map[string]int `json:"reactions"`
	Mine      *string        `json:"mine,omitempty"`
	Comments  []Comment      `json:"comments"`
}

// statusAuthor returns the status's author if viewer may see it.
func (s *Service) statusAuthor(ctx context.Context, viewer, id uuid.UUID) (uuid.UUID, error) {
	var author uuid.UUID
	err := s.pool.QueryRow(ctx, `SELECT s.author_id FROM statuses s WHERE s.id = $2 AND `+visible, viewer, id).Scan(&author)
	if errors.Is(err, pgx.ErrNoRows) {
		return author, errStatusNotFound
	}
	return author, err
}

func (s *Service) Social(ctx context.Context, p auth.Principal, id uuid.UUID) (Social, error) {
	author, err := s.statusAuthor(ctx, p.AccountID, id)
	if err != nil {
		return Social{}, err
	}
	out := Social{Reactions: map[string]int{}, Comments: []Comment{}}
	rows, err := s.pool.Query(ctx, `SELECT reaction, viewer_id = $2 FROM status_views WHERE status_id = $1 AND reaction IS NOT NULL`, id, p.AccountID)
	if err != nil {
		return out, err
	}
	for rows.Next() {
		var r string
		var mine bool
		if err := rows.Scan(&r, &mine); err != nil {
			rows.Close()
			return out, err
		}
		out.Reactions[r]++
		if mine {
			rr := r
			out.Mine = &rr
		}
	}
	rows.Close()
	rows, err = s.pool.Query(ctx, `SELECT id, author_id, body, created_at FROM status_comments WHERE status_id = $1 ORDER BY created_at LIMIT 300`, id)
	if err != nil {
		return out, err
	}
	var ids []uuid.UUID
	for rows.Next() {
		var c Comment
		if err := rows.Scan(&c.ID, &c.AuthorID, &c.Body, &c.CreatedAt); err != nil {
			rows.Close()
			return out, err
		}
		c.CanDelete = c.AuthorID == p.AccountID || author == p.AccountID
		out.Comments = append(out.Comments, c)
		ids = append(ids, c.AuthorID)
	}
	rows.Close()
	if len(ids) > 0 {
		users, err := s.users.UsersByID(ctx, ids)
		if err != nil {
			return out, err
		}
		kept := out.Comments[:0]
		for _, c := range out.Comments {
			if u, ok := users[c.AuthorID]; ok {
				c.Name, c.Avatar = u.DisplayName, u.Avatar
				kept = append(kept, c)
			}
		}
		out.Comments = kept
	}
	return out, nil
}

// AddComment posts a comment; the status author is told live.
func (s *Service) AddComment(ctx context.Context, p auth.Principal, id uuid.UUID, body string) (Comment, error) {
	body = strings.TrimSpace(body)
	if body == "" || utf8.RuneCountInString(body) > 500 {
		return Comment{}, apperr.Invalid("invalid_comment", "Comments can be 1–500 characters")
	}
	author, err := s.statusAuthor(ctx, p.AccountID, id)
	if err != nil {
		return Comment{}, err
	}
	if author == official.AccountID { // nobody reads them, and they'd be public to every user
		return Comment{}, apperr.Invalid("comments_off", "Comments are off for Pingo updates")
	}
	c := Comment{ID: uuid.Must(uuid.NewV7()), AuthorID: p.AccountID, Body: body, CreatedAt: s.now().UTC(), CanDelete: true}
	if _, err := s.pool.Exec(ctx, `INSERT INTO status_comments (id, status_id, author_id, body, created_at) VALUES ($1, $2, $3, $4, $5)`,
		c.ID, id, p.AccountID, body, c.CreatedAt); err != nil {
		return Comment{}, err
	}
	if author != p.AccountID && s.notify != nil {
		s.notify.Notify([]uuid.UUID{author}, map[string]any{"type": "status.comment", "status_id": id})
	}
	return c, nil
}

func (s *Service) DeleteComment(ctx context.Context, p auth.Principal, id, comment uuid.UUID) error {
	author, err := s.statusAuthor(ctx, p.AccountID, id)
	if err != nil {
		return err
	}
	tag, err := s.pool.Exec(ctx, `DELETE FROM status_comments WHERE id = $1 AND status_id = $2 AND (author_id = $3 OR $4)`, comment, id, p.AccountID, author == p.AccountID)
	if err == nil && tag.RowsAffected() == 0 {
		return apperr.NotFound("Comment not found")
	}
	return err
}

func (s *Service) socialRoutes(mux *http.ServeMux, a auth.Authenticator, limit *httpx.RateLimiter) {
	mux.HandleFunc("GET /v1/status/{id}/social", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := pathID(r, "id")
		if err != nil {
			return 0, nil, err
		}
		v, err := s.Social(r.Context(), p, id)
		return http.StatusOK, v, err
	}))
	mux.HandleFunc("POST /v1/status/{id}/comments", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := pathID(r, "id")
		if err != nil {
			return 0, nil, err
		}
		if !limit.Allow(p.DeviceID.String()) {
			return 0, nil, apperr.RateLimited()
		}
		var in struct {
			Body string `json:"body"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		c, err := s.AddComment(r.Context(), p, id, in.Body)
		return http.StatusCreated, c, err
	}))
	mux.HandleFunc("DELETE /v1/status/{id}/comments/{comment}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := pathID(r, "id")
		if err != nil {
			return 0, nil, err
		}
		cid, err := pathID(r, "comment")
		if err != nil {
			return 0, nil, err
		}
		return http.StatusNoContent, nil, s.DeleteComment(r.Context(), p, id, cid)
	}))
}
