package stories

import (
	"context"
	"io"
	"net/http"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/conversations"
	"pingo/server/internal/httpx"
	"pingo/server/internal/official"
)

// Official statuses: photo, video or text updates from the built-in "Pingo ✓" account, posted by
// the operator from the admin page. Everyone sees them in their status list for 24 hours; they
// take reactions but not comments or replies.

// StatusUploader stores admin-uploaded status media (implemented by conversations.Service).
type StatusUploader interface {
	UploadStatusFile(ctx context.Context, accountID uuid.UUID, body io.Reader, kind string) (conversations.AttachmentInfo, error)
}

var officialPrincipal = auth.Principal{AccountID: official.AccountID}

// PostOfficial publishes a status as the official account, visible to everyone.
func (s *Service) PostOfficial(ctx context.Context, in PostInput) (Status, error) {
	in.Audience = AudiencePublic
	st, err := s.Post(ctx, officialPrincipal, in)
	if err != nil {
		return Status{}, err
	}
	// Refresh the status list of everyone who has the app open (no push: statuses are quiet).
	if c, ok := s.notify.(interface{ ConnectedAccounts() []uuid.UUID }); ok {
		s.notify.Notify(c.ConnectedAccounts(), map[string]any{"type": "status.new", "author_id": official.AccountID, "status_id": st.ID})
	}
	return st, nil
}

// OfficialStatuses lists the official account's live statuses with view counts.
func (s *Service) OfficialStatuses(ctx context.Context) ([]Status, error) {
	g, err := s.ByAuthor(ctx, officialPrincipal, official.AccountID)
	return g.Statuses, err
}

// AdminRoutes registers the operator's endpoints. isAdmin checks the admin token (appconfig).
func (s *Service) AdminRoutes(mux *http.ServeMux, isAdmin func(*http.Request) error, up StatusUploader) {
	admin := func(fn func(r *http.Request) (int, any, error)) http.HandlerFunc {
		return func(w http.ResponseWriter, r *http.Request) {
			if err := isAdmin(r); err != nil {
				httpx.Error(w, r, err)
				return
			}
			status, body, err := fn(r)
			if err != nil {
				httpx.Error(w, r, err)
				return
			}
			if body == nil {
				w.WriteHeader(status)
				return
			}
			httpx.JSON(w, status, body)
		}
	}
	// Raw photo or video body; ?kind=image|video. Returns the attachment to post.
	mux.HandleFunc("POST /v1/admin/status/media", admin(func(r *http.Request) (int, any, error) {
		a, err := up.UploadStatusFile(r.Context(), official.AccountID, r.Body, r.URL.Query().Get("kind"))
		return http.StatusCreated, a, err
	}))
	mux.HandleFunc("POST /v1/admin/status", admin(func(r *http.Request) (int, any, error) {
		var in PostInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		st, err := s.PostOfficial(r.Context(), in)
		return http.StatusCreated, st, err
	}))
	mux.HandleFunc("GET /v1/admin/status", admin(func(r *http.Request) (int, any, error) {
		sts, err := s.OfficialStatuses(r.Context())
		if sts == nil {
			sts = []Status{}
		}
		return http.StatusOK, map[string]any{"statuses": sts}, err
	}))
	mux.HandleFunc("DELETE /v1/admin/status/{id}", admin(func(r *http.Request) (int, any, error) {
		id, err := uuid.Parse(r.PathValue("id"))
		if err != nil {
			return 0, nil, apperr.NotFound("Status not found")
		}
		return http.StatusNoContent, nil, s.Delete(r.Context(), officialPrincipal, id)
	}))
}

// RunDrops refreshes viewers' status lists when a "Drop later" status goes live, so it appears
// at its time without anyone reopening the app. Statuses that dropped while the server was
// down simply show up on the next load.
func (s *Service) RunDrops(ctx context.Context) {
	last := s.now()
	t := time.NewTicker(20 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
		now := s.now()
		rows, err := s.pool.Query(ctx, `SELECT id, author_id, audience FROM statuses WHERE deleted_at IS NULL AND created_at > $1 AND created_at <= $2`, last, now)
		if err != nil {
			continue
		}
		type drop struct {
			id, author uuid.UUID
			audience   string
		}
		var drops []drop
		for rows.Next() {
			var d drop
			if rows.Scan(&d.id, &d.author, &d.audience) == nil {
				drops = append(drops, d)
			}
		}
		rows.Close()
		last = now
		for _, d := range drops {
			var ids []uuid.UUID
			if d.audience == AudiencePublic {
				ids, _ = s.conns.Connections(ctx, d.author)
			} else if r, err := s.pool.Query(ctx, `SELECT account_id FROM status_audience WHERE status_id = $1`, d.id); err == nil {
				ids, _ = pgx.CollectRows(r, pgx.RowTo[uuid.UUID])
			}
			s.notify.Notify(append(ids, d.author), map[string]any{"type": "status.new", "author_id": d.author, "status_id": d.id})
		}
	}
}
