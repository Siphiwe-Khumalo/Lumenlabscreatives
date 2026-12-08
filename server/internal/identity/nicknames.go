package identity

import (
	"context"
	"net/http"
	"strings"
	"unicode/utf8"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

// Nicknames are private: only the person who set one ever sees it.

func (s *Service) Nicknames(ctx context.Context, p auth.Principal) (map[string]string, error) {
	rows, err := s.pool.Query(ctx, `SELECT target_id, nickname FROM nicknames WHERE owner_id = $1`, p.AccountID)
	if err != nil {
		return nil, err
	}
	out := map[string]string{}
	defer rows.Close()
	for rows.Next() {
		var id uuid.UUID
		var n string
		if err := rows.Scan(&id, &n); err != nil {
			return nil, err
		}
		out[id.String()] = n
	}
	return out, rows.Err()
}

// SetNickname sets ("" clears) what the caller calls target.
func (s *Service) SetNickname(ctx context.Context, p auth.Principal, target uuid.UUID, nick string) error {
	nick = strings.Join(strings.Fields(nick), " ")
	if nick == "" {
		_, err := s.pool.Exec(ctx, `DELETE FROM nicknames WHERE owner_id = $1 AND target_id = $2`, p.AccountID, target)
		return err
	}
	if utf8.RuneCountInString(nick) > 40 {
		return apperr.Invalid("nickname_too_long", "Nicknames can be up to 40 characters")
	}
	if target == p.AccountID {
		return apperr.Invalid("nickname_self", "You can't give yourself a nickname")
	}
	tag, err := s.pool.Exec(ctx, `INSERT INTO nicknames (owner_id, target_id, nickname)
		SELECT $1, id, $3 FROM accounts WHERE id = $2
		ON CONFLICT (owner_id, target_id) DO UPDATE SET nickname = EXCLUDED.nickname, updated_at = now()`, p.AccountID, target, nick)
	if err == nil && tag.RowsAffected() == 0 {
		return apperr.NotFound("User not found")
	}
	return err
}

func (s *Service) nicknameRoutes(mux *http.ServeMux) {
	mux.HandleFunc("GET /v1/nicknames", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		m, err := s.Nicknames(r.Context(), p)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]any{"nicknames": m})
	}))
	set := func(w http.ResponseWriter, r *http.Request, p auth.Principal, nick string) {
		id, err := uuid.Parse(r.PathValue("account"))
		if err != nil {
			httpx.Error(w, r, apperr.NotFound("User not found"))
			return
		}
		if err := s.SetNickname(r.Context(), p, id, nick); err != nil {
			httpx.Error(w, r, err)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	}
	mux.HandleFunc("PUT /v1/nicknames/{account}", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		var in struct {
			Nickname string `json:"nickname"`
		}
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		set(w, r, p, in.Nickname)
	}))
	mux.HandleFunc("DELETE /v1/nicknames/{account}", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		set(w, r, p, "")
	}))
}
