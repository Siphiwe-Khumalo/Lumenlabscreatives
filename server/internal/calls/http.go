package calls

import (
	"net/http"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

func (s *Service) Routes(mux *http.ServeMux, a auth.Authenticator, rateLimits bool) {
	start := httpx.NewRateLimiter(20, 5)
	sig := httpx.NewRateLimiter(1200, 300) // ICE candidates arrive in bursts
	start.Disabled, sig.Disabled = !rateLimits, !rateLimits
	h := func(l *httpx.RateLimiter, fn func(r *http.Request, p auth.Principal) (int, any, error)) http.HandlerFunc {
		return auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
			if l != nil && !l.Allow(p.DeviceID.String()) {
				httpx.Error(w, r, apperr.RateLimited())
				return
			}
			st, body, err := fn(r, p)
			if err != nil {
				httpx.Error(w, r, err)
				return
			}
			if body == nil {
				w.WriteHeader(st)
				return
			}
			httpx.JSON(w, st, body)
		})
	}
	id := func(r *http.Request) (uuid.UUID, error) {
		x, err := uuid.Parse(r.PathValue("id"))
		if err != nil {
			return x, errNF
		}
		return x, nil
	}
	mux.HandleFunc("POST /v1/calls", h(start, func(r *http.Request, p auth.Principal) (int, any, error) {
		var in struct {
			ConversationID uuid.UUID `json:"conversation_id"`
			Video          bool      `json:"video"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		c, err := s.Start(r.Context(), p, in.ConversationID, in.Video)
		return 201, map[string]any{"call": c, "ice_servers": s.ICEServers(p)}, err
	}))
	mux.HandleFunc("GET /v1/calls", h(nil, func(r *http.Request, p auth.Principal) (int, any, error) {
		cs, err := s.History(r.Context(), p)
		return 200, map[string]any{"calls": cs}, err
	}))
	mux.HandleFunc("GET /v1/calls/active", h(nil, func(r *http.Request, p auth.Principal) (int, any, error) {
		c, err := s.Active(r.Context(), p)
		return 200, map[string]any{"call": c, "ice_servers": s.ICEServers(p)}, err
	}))
	mux.HandleFunc("GET /v1/calls/ice-servers", h(nil, func(r *http.Request, p auth.Principal) (int, any, error) {
		return 200, map[string]any{"ice_servers": s.ICEServers(p)}, nil
	}))
	action := func(fn func(r *http.Request, p auth.Principal, id uuid.UUID) (Call, error)) http.HandlerFunc {
		return h(start, func(r *http.Request, p auth.Principal) (int, any, error) {
			x, err := id(r)
			if err != nil {
				return 0, nil, err
			}
			c, err := fn(r, p, x)
			return 200, map[string]any{"call": c, "ice_servers": s.ICEServers(p)}, err
		})
	}
	mux.HandleFunc("POST /v1/calls/{id}/accept", action(func(r *http.Request, p auth.Principal, x uuid.UUID) (Call, error) { return s.Accept(r.Context(), p, x) }))
	mux.HandleFunc("POST /v1/calls/{id}/decline", action(func(r *http.Request, p auth.Principal, x uuid.UUID) (Call, error) {
		return s.Hangup(r.Context(), p, x, "")
	}))
	mux.HandleFunc("POST /v1/calls/{id}/end", action(func(r *http.Request, p auth.Principal, x uuid.UUID) (Call, error) {
		return s.Hangup(r.Context(), p, x, r.URL.Query().Get("reason"))
	}))
	mux.HandleFunc("POST /v1/calls/{id}/signal", h(sig, func(r *http.Request, p auth.Principal) (int, any, error) {
		x, err := id(r)
		if err != nil {
			return 0, nil, err
		}
		var in SignalInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 204, nil, s.Signal(r.Context(), p, x, in)
	}))
}
