package communities

import (
	"net/http"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

func route(a auth.Authenticator, fn func(r *http.Request, p auth.Principal) (int, any, error)) http.HandlerFunc {
	return auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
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

func idOf(r *http.Request, name string) (uuid.UUID, error) {
	id, err := uuid.Parse(r.PathValue(name))
	if err != nil {
		return uuid.Nil, errNF
	}
	return id, nil
}

// Routes registers community endpoints.
func (s *Service) Routes(mux *http.ServeMux, a auth.Authenticator, rateLimits bool) {
	lim := httpx.NewRateLimiter(60, 20)
	lim.Disabled = !rateLimits
	limited := func(p auth.Principal) error {
		if !lim.Allow(p.DeviceID.String()) {
			return apperr.RateLimited()
		}
		return nil
	}
	with := func(fn func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error)) http.HandlerFunc {
		return route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
			id, err := idOf(r, "id")
			if err != nil {
				return 0, nil, err
			}
			return fn(r, p, id)
		})
	}
	mux.HandleFunc("GET /v1/communities", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		cs, err := s.Mine(r.Context(), p)
		return 200, map[string]any{"communities": cs}, err
	}))
	mux.HandleFunc("POST /v1/communities", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		if err := limited(p); err != nil {
			return 0, nil, err
		}
		var in CreateInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		c, err := s.Create(r.Context(), p, in)
		return 201, c, err
	}))
	mux.HandleFunc("POST /v1/communities/discover", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		var in struct {
			Query string `json:"query"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		cs, err := s.Discover(r.Context(), p, in.Query)
		return 200, map[string]any{"communities": cs}, err
	}))
	mux.HandleFunc("GET /v1/community-invites/{code}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		c, err := s.ByInvite(r.Context(), p, r.PathValue("code"))
		return 200, c, err
	}))
	mux.HandleFunc("GET /v1/communities/{id}", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		c, err := s.Get(r.Context(), p, id)
		return 200, c, err
	}))
	mux.HandleFunc("PATCH /v1/communities/{id}", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		var in Update
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		c, err := s.UpdateCommunity(r.Context(), p, id, in)
		return 200, c, err
	}))
	mux.HandleFunc("POST /v1/communities/{id}/join", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		if err := limited(p); err != nil {
			return 0, nil, err
		}
		var in struct {
			Invite string `json:"invite"`
		}
		if r.ContentLength != 0 {
			if err := httpx.Decode(nil, r, &in); err != nil {
				return 0, nil, err
			}
		}
		c, err := s.Join(r.Context(), p, id, in.Invite)
		return 200, c, err
	}))
	mux.HandleFunc("POST /v1/communities/{id}/leave", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		return 204, nil, s.Leave(r.Context(), p, id)
	}))
	mux.HandleFunc("GET /v1/communities/{id}/members", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		ms, err := s.Members(r.Context(), p, id)
		return 200, map[string]any{"members": ms}, err
	}))
	mux.HandleFunc("POST /v1/communities/{id}/members/{account}", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		target, err := idOf(r, "account")
		if err != nil {
			return 0, nil, apperr.NotFound("Member not found")
		}
		var in struct {
			Action string `json:"action"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 204, nil, s.Moderate(r.Context(), p, id, target, in.Action)
	}))
	mux.HandleFunc("POST /v1/communities/{id}/board", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		c, err := s.EnsureBoard(r.Context(), p, id)
		return http.StatusOK, c, err
	}))
	mux.HandleFunc("POST /v1/communities/{id}/channels", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		var in struct {
			Name string `json:"name"`
			Kind string `json:"kind"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		c, err := s.CreateChannel(r.Context(), p, id, in.Name, in.Kind)
		return 201, c, err
	}))
	mux.HandleFunc("POST /v1/communities/{id}/invites", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		inv, err := s.CreateInvite(r.Context(), p, id)
		return 201, inv, err
	}))
	mux.HandleFunc("POST /v1/communities/{id}/reports", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		if err := limited(p); err != nil {
			return 0, nil, err
		}
		var in ReportInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 204, nil, s.Report(r.Context(), p, id, in)
	}))
	mux.HandleFunc("GET /v1/communities/{id}/reports", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		rs, err := s.Reports(r.Context(), p, id)
		return 200, map[string]any{"reports": rs}, err
	}))
	mux.HandleFunc("POST /v1/communities/{id}/reports/{report}", with(func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		rid, err := idOf(r, "report")
		if err != nil {
			return 0, nil, apperr.NotFound("Report not found")
		}
		var in struct {
			Outcome string `json:"outcome"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 204, nil, s.ResolveReport(r.Context(), p, id, rid, in.Outcome)
	}))
}
