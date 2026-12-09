package conversations

import (
	"context"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

// PostComment is a comment under a channel post.
type PostComment struct {
	ID        uuid.UUID `json:"id"`
	AuthorID  uuid.UUID `json:"author_id"`
	Name      string    `json:"name"`
	Avatar    *string   `json:"avatar,omitempty"`
	Body      string    `json:"body"`
	CreatedAt time.Time `json:"created_at"`
	CanDelete bool      `json:"can_delete"`
}

func (s *Service) channelMember(ctx context.Context, p auth.Principal, convID uuid.UUID) (membership, error) {
	mem, err := requireActive(ctx, s.pool, convID, p.AccountID, false)
	if err != nil {
		return mem, err
	}
	if mem.Kind != "channel" {
		return mem, apperr.Invalid("not_a_channel", "Comments are only for channel posts")
	}
	return mem, nil
}

func (s *Service) postExists(ctx context.Context, convID uuid.UUID, seq int64) error {
	var ok bool
	if err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM messages WHERE conversation_id = $1 AND seq = $2 AND msg_type = 'user')`, convID, seq).Scan(&ok); err != nil {
		return err
	}
	if !ok {
		return apperr.NotFound("Post not found")
	}
	return nil
}

func (s *Service) Comments(ctx context.Context, p auth.Principal, convID uuid.UUID, seq int64) ([]PostComment, error) {
	mem, err := s.channelMember(ctx, p, convID)
	if err != nil {
		return nil, err
	}
	rows, err := s.pool.Query(ctx, `SELECT c.id, c.author_id, a.display_name, a.avatar, c.body, c.created_at
		FROM channel_comments c JOIN accounts a ON a.id = c.author_id
		WHERE c.conversation_id = $1 AND c.seq = $2 ORDER BY c.created_at LIMIT 500`, convID, seq)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []PostComment{}
	for rows.Next() {
		var c PostComment
		if err := rows.Scan(&c.ID, &c.AuthorID, &c.Name, &c.Avatar, &c.Body, &c.CreatedAt); err != nil {
			return nil, err
		}
		c.CanDelete = c.AuthorID == p.AccountID || mem.isAdmin()
		out = append(out, c)
	}
	return out, rows.Err()
}

func (s *Service) AddPostComment(ctx context.Context, p auth.Principal, convID uuid.UUID, seq int64, body string) (PostComment, error) {
	body = strings.TrimSpace(body)
	if body == "" || utf8.RuneCountInString(body) > 1000 {
		return PostComment{}, apperr.Invalid("invalid_comment", "Comments can be 1–1000 characters")
	}
	if _, err := s.channelMember(ctx, p, convID); err != nil {
		return PostComment{}, err
	}
	if err := s.postExists(ctx, convID, seq); err != nil {
		return PostComment{}, err
	}
	c := PostComment{ID: uuid.Must(uuid.NewV7()), AuthorID: p.AccountID, Body: body, CreatedAt: time.Now().UTC(), CanDelete: true}
	if _, err := s.pool.Exec(ctx, `INSERT INTO channel_comments (id, conversation_id, seq, author_id, body, created_at) VALUES ($1, $2, $3, $4, $5, $6)`,
		c.ID, convID, seq, p.AccountID, body, c.CreatedAt); err != nil {
		return PostComment{}, err
	}
	return c, nil
}

func (s *Service) DeletePostComment(ctx context.Context, p auth.Principal, convID uuid.UUID, seq int64, id uuid.UUID) error {
	mem, err := s.channelMember(ctx, p, convID)
	if err != nil {
		return err
	}
	tag, err := s.pool.Exec(ctx, `DELETE FROM channel_comments WHERE id = $1 AND conversation_id = $2 AND seq = $3 AND (author_id = $4 OR $5)`,
		id, convID, seq, p.AccountID, mem.isAdmin())
	if err == nil && tag.RowsAffected() == 0 {
		return apperr.NotFound("Comment not found")
	}
	return err
}

// CommentCounts: how many comments each post in the channel has (seq → count).
func (s *Service) CommentCounts(ctx context.Context, p auth.Principal, convID uuid.UUID) (map[string]int, error) {
	if _, err := s.channelMember(ctx, p, convID); err != nil {
		return nil, err
	}
	rows, err := s.pool.Query(ctx, `SELECT seq, count(*) FROM channel_comments WHERE conversation_id = $1 GROUP BY seq`, convID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[string]int{}
	for rows.Next() {
		var seq int64
		var n int
		if err := rows.Scan(&seq, &n); err != nil {
			return nil, err
		}
		out[strconv.FormatInt(seq, 10)] = n
	}
	return out, rows.Err()
}

func (s *Service) commentRoutes(mux *http.ServeMux, a auth.Authenticator, lim *httpx.RateLimiter) {
	ids := func(r *http.Request) (uuid.UUID, int64, error) {
		id, err := uuid.Parse(r.PathValue("id"))
		if err != nil {
			return id, 0, errNotFound
		}
		seq, err := strconv.ParseInt(r.PathValue("seq"), 10, 64)
		if err != nil || seq <= 0 {
			return id, 0, apperr.NotFound("Post not found")
		}
		return id, seq, nil
	}
	mux.HandleFunc("GET /v1/conversations/{id}/comment-counts", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := uuid.Parse(r.PathValue("id"))
		if err != nil {
			return 0, nil, errNotFound
		}
		m, err := s.CommentCounts(r.Context(), p, id)
		return http.StatusOK, map[string]any{"counts": m}, err
	}))
	mux.HandleFunc("GET /v1/conversations/{id}/messages/{seq}/comments", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, seq, err := ids(r)
		if err != nil {
			return 0, nil, err
		}
		cs, err := s.Comments(r.Context(), p, id, seq)
		return http.StatusOK, map[string]any{"comments": cs}, err
	}))
	mux.HandleFunc("POST /v1/conversations/{id}/messages/{seq}/comments", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, seq, err := ids(r)
		if err != nil {
			return 0, nil, err
		}
		if !lim.Allow(p.DeviceID.String()) {
			return 0, nil, apperr.RateLimited()
		}
		var in struct {
			Body string `json:"body"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		c, err := s.AddPostComment(r.Context(), p, id, seq, in.Body)
		return http.StatusCreated, c, err
	}))
	mux.HandleFunc("DELETE /v1/conversations/{id}/messages/{seq}/comments/{comment}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, seq, err := ids(r)
		if err != nil {
			return 0, nil, err
		}
		cid, err := uuid.Parse(r.PathValue("comment"))
		if err != nil {
			return 0, nil, apperr.NotFound("Comment not found")
		}
		return http.StatusNoContent, nil, s.DeletePostComment(r.Context(), p, id, seq, cid)
	}))
}
