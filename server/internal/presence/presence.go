// Package presence tells contacts when someone is online. Only accepted one-to-one contacts
// see it, only while both have "show when I'm online" on (reciprocal), and nothing is stored:
// it is derived from live WebSocket connections. No "last seen" is kept.
package presence

import (
	"context"
	"net/http"
	"time"

	"github.com/google/uuid"

	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

// Connections is implemented by conversations.Service.
type Connections interface {
	Connections(ctx context.Context, accountID uuid.UUID) ([]uuid.UUID, error)
}

// Privacy is implemented by identity.Service.
type Privacy interface {
	OnlineHidden(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]bool, error)
}

// Hub is implemented by realtime.Hub.
type Hub interface {
	Connected(accountID uuid.UUID) bool
	Notify(accountIDs []uuid.UUID, event any)
}

// Service computes and broadcasts presence.
type Service struct {
	conns   Connections
	privacy Privacy
	hub     Hub
}

// New constructs the service.
func New(c Connections, p Privacy, h Hub) *Service { return &Service{conns: c, privacy: p, hub: h} }

// visibleTo returns the contacts allowed to see accountID's presence (both sides sharing).
func (s *Service) visibleTo(ctx context.Context, accountID uuid.UUID) ([]uuid.UUID, error) {
	contacts, err := s.conns.Connections(ctx, accountID)
	if err != nil || len(contacts) == 0 {
		return nil, err
	}
	hidden, err := s.privacy.OnlineHidden(ctx, append(contacts, accountID))
	if err != nil || hidden[accountID] {
		return nil, err
	}
	out := contacts[:0]
	for _, c := range contacts {
		if !hidden[c] {
			out = append(out, c)
		}
	}
	return out, nil
}

// Changed is the hub callback for an account's first/last connection.
func (s *Service) Changed(accountID uuid.UUID, online bool) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	ids, err := s.visibleTo(ctx, accountID)
	if err != nil || len(ids) == 0 {
		return
	}
	s.hub.Notify(ids, map[string]any{"type": "presence", "account_id": accountID, "online": online})
}

// Online lists my contacts who are online now and visible to me.
func (s *Service) Online(ctx context.Context, me uuid.UUID) ([]uuid.UUID, error) {
	ids, err := s.visibleTo(ctx, me) // symmetric: the same people may see me and I them
	if err != nil {
		return nil, err
	}
	out := []uuid.UUID{}
	for _, id := range ids {
		if s.hub.Connected(id) {
			out = append(out, id)
		}
	}
	return out, nil
}

// Routes registers GET /v1/presence.
func (s *Service) Routes(mux *http.ServeMux, a auth.Authenticator) {
	mux.HandleFunc("GET /v1/presence", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		ids, err := s.Online(r.Context(), p.AccountID)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]any{"online": ids})
	}))
}
