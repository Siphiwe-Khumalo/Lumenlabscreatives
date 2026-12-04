package identity

import (
	"net/http"
	"strconv"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

// Routes registers identity endpoints (docs/API_SPECIFICATION.md §3).
func (s *Service) Routes(mux *http.ServeMux, trustProxy, rateLimits bool) {
	ipKey := func(r *http.Request) string { return httpx.ClientIP(r, trustProxy) }
	authLimit := httpx.NewRateLimiter(20, 10)    // login/register/refresh per IP
	lookupLimit := httpx.NewRateLimiter(120, 30) // availability/search per IP
	authLimit.Disabled, lookupLimit.Disabled = !rateLimits, !rateLimits

	mux.HandleFunc("GET /v1/usernames/{name}/availability", lookupLimit.Limit(ipKey, func(w http.ResponseWriter, r *http.Request) {
		ok, err := s.UsernameAvailable(r.Context(), r.PathValue("name"))
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]bool{"available": ok})
	}))

	mux.HandleFunc("POST /v1/accounts", authLimit.Limit(ipKey, func(w http.ResponseWriter, r *http.Request) {
		var in RegisterInput
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		t, err := s.Register(r.Context(), in)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusCreated, t)
	}))

	mux.HandleFunc("POST /v1/sessions", authLimit.Limit(ipKey, func(w http.ResponseWriter, r *http.Request) {
		var in struct {
			Username string `json:"username"`
			Password string `json:"password"`
			Platform string `json:"platform"`
		}
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		t, err := s.Login(r.Context(), in.Username, in.Password, in.Platform)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, t)
	}))

	mux.HandleFunc("POST /v1/sessions/refresh", authLimit.Limit(ipKey, func(w http.ResponseWriter, r *http.Request) {
		var in struct {
			RefreshToken string `json:"refresh_token"`
		}
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		if in.RefreshToken == "" {
			httpx.Error(w, r, apperr.BadRequest("refresh_token is required"))
			return
		}
		t, err := s.Refresh(r.Context(), in.RefreshToken)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, t)
	}))

	mux.HandleFunc("DELETE /v1/sessions/current", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		if err := s.Logout(r.Context(), p); err != nil {
			httpx.Error(w, r, err)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	}))

	mux.HandleFunc("GET /v1/me", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		pr, err := s.Me(r.Context(), p)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, pr)
	}))

	mux.HandleFunc("PATCH /v1/me", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		var in ProfileUpdate
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		pr, err := s.UpdateProfile(r.Context(), p, in)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, pr)
	}))

	mux.HandleFunc("GET /v1/users/{username}", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		u, err := s.UserByUsername(r.Context(), r.PathValue("username"))
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, u)
	}))

	mux.HandleFunc("GET /v1/users", auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		if !lookupLimit.Allow("search:" + p.AccountID.String()) {
			httpx.Error(w, r, apperr.RateLimited())
			return
		}
		limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
		if limit <= 0 || limit > 50 {
			limit = 20
		}
		users, err := s.SearchUsers(r.Context(), p, r.URL.Query().Get("query"), limit)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]any{"users": users})
	}))
}
