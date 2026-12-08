package ai

import (
	"net/http"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

func (s *Service) Routes(mux *http.ServeMux, a auth.Authenticator, rateLimits bool) {
	burst := httpx.NewRateLimiter(30, 6) // per device, on top of the daily limit
	burst.Disabled = !rateLimits
	mux.HandleFunc("GET /v1/ai/status", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		st, err := s.Status(r.Context(), p.AccountID)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, 200, st)
	}))
	mux.HandleFunc("POST /v1/ai/chat", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		if !burst.Allow(p.DeviceID.String()) {
			httpx.Error(w, r, apperr.RateLimited())
			return
		}
		var in struct {
			Messages []Turn `json:"messages"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		rep, err := s.Chat(r.Context(), p.AccountID, in.Messages)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, 200, rep)
	}))
}
