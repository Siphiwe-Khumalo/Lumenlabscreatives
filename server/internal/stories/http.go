package stories

import (
	"net/http"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

type handlerFn func(r *http.Request, p auth.Principal) (int, any, error)

func route(a auth.Authenticator, fn handlerFn) http.HandlerFunc {
	return auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		status, body, err := fn(r, p)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		if body == nil {
			w.WriteHeader(status)
			return
		}
		httpx.JSON(w, status, body)
	})
}

func pathID(r *http.Request, name string) (uuid.UUID, error) {
	id, err := uuid.Parse(r.PathValue(name))
	if err != nil {
		return uuid.Nil, errStatusNotFound
	}
	return id, nil
}

// Routes registers status endpoints (docs/API_SPECIFICATION.md §11).
func (s *Service) Routes(mux *http.ServeMux, a auth.Authenticator, rateLimits bool) {
	postLimit := httpx.NewRateLimiter(30, 10)
	postLimit.Disabled = !rateLimits
	commentLimit := httpx.NewRateLimiter(60, 15)
	commentLimit.Disabled = !rateLimits
	s.socialRoutes(mux, a, commentLimit)

	mux.HandleFunc("GET /v1/status", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		gs, err := s.Feed(r.Context(), p)
		return http.StatusOK, map[string]any{"groups": gs}, err
	}))
	mux.HandleFunc("POST /v1/status", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		if !postLimit.Allow(p.DeviceID.String()) {
			return 0, nil, apperr.RateLimited()
		}
		var in PostInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		st, err := s.Post(r.Context(), p, in)
		return http.StatusCreated, st, err
	}))
	mux.HandleFunc("GET /v1/status-users/{account}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := pathID(r, "account")
		if err != nil {
			return 0, nil, apperr.NotFound("User not found")
		}
		g, err := s.ByAuthor(r.Context(), p, id)
		return http.StatusOK, g, err
	}))
	mux.HandleFunc("DELETE /v1/status/{id}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := pathID(r, "id")
		if err != nil {
			return 0, nil, err
		}
		return http.StatusNoContent, nil, s.Delete(r.Context(), p, id)
	}))
	mux.HandleFunc("POST /v1/status/{id}/view", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := pathID(r, "id")
		if err != nil {
			return 0, nil, err
		}
		var in struct {
			Reaction *string `json:"reaction"`
		}
		if r.ContentLength != 0 {
			if err := httpx.Decode(nil, r, &in); err != nil {
				return 0, nil, err
			}
		}
		return http.StatusNoContent, nil, s.MarkViewed(r.Context(), p, id, in.Reaction)
	}))
	mux.HandleFunc("GET /v1/status/{id}/viewers", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := pathID(r, "id")
		if err != nil {
			return 0, nil, err
		}
		vs, err := s.Viewers(r.Context(), p, id)
		return http.StatusOK, map[string]any{"viewers": vs}, err
	}))
	mux.HandleFunc("GET /v1/status-settings", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		set, err := s.Settings(r.Context(), p)
		return http.StatusOK, set, err
	}))
	mux.HandleFunc("PUT /v1/status-settings", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		var in SettingsUpdate
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		set, err := s.UpdateSettings(r.Context(), p, in)
		return http.StatusOK, set, err
	}))
	mute := func(muted bool) handlerFn {
		return func(r *http.Request, p auth.Principal) (int, any, error) {
			id, err := pathID(r, "account")
			if err != nil {
				return 0, nil, apperr.NotFound("User not found")
			}
			return http.StatusNoContent, nil, s.SetMuted(r.Context(), p, id, muted)
		}
	}
	mux.HandleFunc("PUT /v1/status-mutes/{account}", route(a, mute(true)))
	mux.HandleFunc("DELETE /v1/status-mutes/{account}", route(a, mute(false)))
}
