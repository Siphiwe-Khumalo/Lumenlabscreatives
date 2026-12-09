package identity

import (
	"github.com/google/uuid"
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
	s.nicknameRoutes(mux)
	s.blockRoutes(mux)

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

	public := func(fn func(r *http.Request) (int, any, error)) http.HandlerFunc {
		return authLimit.Limit(ipKey, func(w http.ResponseWriter, r *http.Request) {
			st, body, err := fn(r)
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
	type emailCode struct {
		Email       string `json:"email"`
		Code        string `json:"code"`
		Platform    string `json:"platform"`
		NewPassword string `json:"new_password"`
	}
	mux.HandleFunc("POST /v1/email/verify", public(func(r *http.Request) (int, any, error) {
		var in emailCode
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		t, err := s.VerifyEmail(r.Context(), in.Email, in.Code, in.Platform)
		return 200, t, err
	}))
	mux.HandleFunc("POST /v1/email/resend", public(func(r *http.Request) (int, any, error) {
		var in emailCode
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 202, nil, s.ResendVerification(r.Context(), in.Email)
	}))
	mux.HandleFunc("POST /v1/password/forgot", public(func(r *http.Request) (int, any, error) {
		var in emailCode
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 202, nil, s.ForgotPassword(r.Context(), in.Email)
	}))
	mux.HandleFunc("POST /v1/password/reset", public(func(r *http.Request) (int, any, error) {
		var in emailCode
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 204, nil, s.ResetPassword(r.Context(), in.Email, in.Code, in.NewPassword)
	}))
	authed := func(fn func(r *http.Request, p auth.Principal) (int, any, error)) http.HandlerFunc {
		return authLimit.Limit(ipKey, auth.Require(s, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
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
		}))
	}
	mux.HandleFunc("GET /v1/me/devices", authed(func(r *http.Request, p auth.Principal) (int, any, error) {
		d, err := s.Devices(r.Context(), p)
		return 200, map[string]any{"devices": d}, err
	}))
	mux.HandleFunc("DELETE /v1/me/devices/{id}", authed(func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := uuid.Parse(r.PathValue("id"))
		if err != nil {
			return 0, nil, apperr.BadRequest("Invalid device id.")
		}
		return 204, nil, s.RevokeDevice(r.Context(), p, id)
	}))
	mux.HandleFunc("POST /v1/me/sessions/revoke-others", authed(func(r *http.Request, p auth.Principal) (int, any, error) {
		return 204, nil, s.RevokeOtherSessions(r.Context(), p)
	}))
	mux.HandleFunc("GET /v1/me/2fa", authed(func(r *http.Request, p auth.Principal) (int, any, error) {
		on, err := s.TwoFactorEnabled(r.Context(), p.AccountID)
		return 200, map[string]any{"enabled": on}, err
	}))
	mux.HandleFunc("POST /v1/me/2fa/setup", authed(func(r *http.Request, p auth.Principal) (int, any, error) {
		out, err := s.BeginTwoFactor(r.Context(), p)
		return 200, out, err
	}))
	mux.HandleFunc("POST /v1/me/2fa/enable", authed(func(r *http.Request, p auth.Principal) (int, any, error) {
		var in struct {
			Code string `json:"code"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		codes, err := s.ConfirmTwoFactor(r.Context(), p, in.Code)
		return 200, map[string]any{"recovery_codes": codes}, err
	}))
	mux.HandleFunc("POST /v1/me/2fa/disable", authed(func(r *http.Request, p auth.Principal) (int, any, error) {
		var in struct {
			Password string `json:"password"`
			Code     string `json:"code"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 204, nil, s.DisableTwoFactor(r.Context(), p, in.Password, in.Code)
	}))
	mux.HandleFunc("POST /v1/me/password", authed(func(r *http.Request, p auth.Principal) (int, any, error) {
		var in struct {
			Current string `json:"current_password"`
			New     string `json:"new_password"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 204, nil, s.ChangePassword(r.Context(), p, in.Current, in.New)
	}))
	mux.HandleFunc("POST /v1/me/email", authed(func(r *http.Request, p auth.Principal) (int, any, error) {
		var in struct {
			Email    string `json:"email"`
			Password string `json:"password"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 202, nil, s.RequestEmailChange(r.Context(), p, in.Email, in.Password)
	}))
	mux.HandleFunc("POST /v1/me/email/confirm", authed(func(r *http.Request, p auth.Principal) (int, any, error) {
		var in emailCode
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 204, nil, s.ConfirmEmailChange(r.Context(), p, in.Email, in.Code)
	}))

	mux.HandleFunc("POST /v1/sessions", authLimit.Limit(ipKey, func(w http.ResponseWriter, r *http.Request) {
		var in struct {
			Username string `json:"username"`
			Password string `json:"password"`
			Platform string `json:"platform"`
			OTP      string `json:"otp"`
		}
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		t, err := s.Login(r.Context(), in.Username, in.Password, in.Platform, in.OTP)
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
