package identity

import (
	"context"
	"net/http"
	"strings"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

// Block stops target from messaging, calling or starting a chat with the caller.
func (s *Service) Block(ctx context.Context, p auth.Principal, target uuid.UUID) error {
	if target == p.AccountID {
		return apperr.Invalid("block_self", "You can't block yourself")
	}
	tag, err := s.pool.Exec(ctx, `INSERT INTO blocks (blocker_id, blocked_id) SELECT $1, id FROM accounts WHERE id = $2 ON CONFLICT DO NOTHING`, p.AccountID, target)
	if err == nil && tag.RowsAffected() == 0 {
		var exists bool
		_ = s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM accounts WHERE id = $1)`, target).Scan(&exists)
		if !exists {
			return apperr.NotFound("User not found")
		}
	}
	return err
}

func (s *Service) Unblock(ctx context.Context, p auth.Principal, target uuid.UUID) error {
	_, err := s.pool.Exec(ctx, `DELETE FROM blocks WHERE blocker_id = $1 AND blocked_id = $2`, p.AccountID, target)
	return err
}

// BlockedIDs lists who the caller has blocked.
func (s *Service) BlockedIDs(ctx context.Context, p auth.Principal) ([]string, error) {
	rows, err := s.pool.Query(ctx, `SELECT blocked_id FROM blocks WHERE blocker_id = $1 ORDER BY created_at DESC`, p.AccountID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []string{}
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		out = append(out, id.String())
	}
	return out, rows.Err()
}

// BlockState reports whether a has blocked b and whether b has blocked a (used by chats and calls).
func (s *Service) BlockState(ctx context.Context, a, b uuid.UUID) (aBlockedB, bBlockedA bool, err error) {
	err = s.pool.QueryRow(ctx, `SELECT
		EXISTS (SELECT 1 FROM blocks WHERE blocker_id = $1 AND blocked_id = $2),
		EXISTS (SELECT 1 FROM blocks WHERE blocker_id = $2 AND blocked_id = $1)`, a, b).Scan(&aBlockedB, &bBlockedA)
	return
}

var reportReasons = map[string]bool{"spam": true, "harassment": true, "inappropriate": true, "scam": true, "underage": true, "other": true}

// Report records a report about target for the Pingo team to review.
func (s *Service) Report(ctx context.Context, p auth.Principal, target uuid.UUID, conv *uuid.UUID, reason, details string) error {
	if target == p.AccountID {
		return apperr.Invalid("report_self", "You can't report yourself")
	}
	if !reportReasons[reason] {
		return apperr.Invalid("invalid_reason", "Choose a reason")
	}
	details = strings.TrimSpace(details)
	if len([]rune(details)) > 1000 {
		return apperr.Invalid("too_long", "Keep the details under 1000 characters")
	}
	var recent int
	if err := s.pool.QueryRow(ctx, `SELECT count(*) FROM user_reports WHERE reporter_id = $1 AND created_at > now() - interval '1 hour'`, p.AccountID).Scan(&recent); err != nil {
		return err
	}
	if recent >= 20 {
		return apperr.RateLimited()
	}
	tag, err := s.pool.Exec(ctx, `INSERT INTO user_reports (id, reporter_id, target_id, conversation_id, reason, details)
		SELECT $1, $2, id, $4, $5, $6 FROM accounts WHERE id = $3`, uuid.Must(uuid.NewV7()), p.AccountID, target, conv, reason, details)
	if err == nil && tag.RowsAffected() == 0 {
		return apperr.NotFound("User not found")
	}
	return err
}

func (s *Service) blockRoutes(mux *http.ServeMux) {
	target := func(r *http.Request) (uuid.UUID, error) {
		id, err := uuid.Parse(r.PathValue("account"))
		if err != nil {
			return id, apperr.NotFound("User not found")
		}
		return id, nil
	}
	mux.HandleFunc("GET /v1/blocks", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		ids, err := s.BlockedIDs(r.Context(), p)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]any{"blocked": ids})
	}))
	mux.HandleFunc("PUT /v1/blocks/{account}", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		id, err := target(r)
		if err == nil {
			err = s.Block(r.Context(), p, id)
		}
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	}))
	mux.HandleFunc("DELETE /v1/blocks/{account}", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		id, err := target(r)
		if err == nil {
			err = s.Unblock(r.Context(), p, id)
		}
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	}))
	mux.HandleFunc("POST /v1/reports", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		var in struct {
			AccountID      uuid.UUID  `json:"account_id"`
			ConversationID *uuid.UUID `json:"conversation_id"`
			Reason         string     `json:"reason"`
			Details        string     `json:"details"`
			Block          bool       `json:"block"`
		}
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		err := s.Report(r.Context(), p, in.AccountID, in.ConversationID, in.Reason, in.Details)
		if err == nil && in.Block {
			err = s.Block(r.Context(), p, in.AccountID)
		}
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	}))
}
