package conversations

import (
	"net/http"
	"strconv"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

// Routes registers conversation endpoints (docs/API_SPECIFICATION.md §5).
func (s *Service) Routes(mux *http.ServeMux, a auth.Authenticator, rateLimits bool) {
	sendLimit := httpx.NewRateLimiter(120, 30) // messages per device per minute
	sendLimit.Disabled = !rateLimits

	convID := func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
		id, err := uuid.Parse(r.PathValue("id"))
		if err != nil {
			httpx.Error(w, r, errNotFound)
			return uuid.Nil, false
		}
		return id, true
	}

	mux.HandleFunc("GET /v1/conversations", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		cs, err := s.List(r.Context(), p)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		if cs == nil {
			cs = []Conversation{}
		}
		httpx.JSON(w, http.StatusOK, map[string]any{"conversations": cs})
	}))

	mux.HandleFunc("POST /v1/conversations", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		var in struct {
			Kind     string `json:"kind"`
			Username string `json:"username"`
		}
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		if in.Kind != "direct" {
			httpx.Error(w, r, apperr.Invalid("unsupported_kind", "Only kind=direct is supported"))
			return
		}
		c, err := s.CreateDirect(r.Context(), p, in.Username)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, c)
	}))

	mux.HandleFunc("GET /v1/conversations/{id}", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		id, ok := convID(w, r)
		if !ok {
			return
		}
		c, err := s.Get(r.Context(), p, id)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, c)
	}))

	mux.HandleFunc("POST /v1/conversations/{id}/accept", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		id, ok := convID(w, r)
		if !ok {
			return
		}
		c, err := s.Accept(r.Context(), p, id)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, c)
	}))

	mux.HandleFunc("GET /v1/conversations/{id}/messages", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		id, ok := convID(w, r)
		if !ok {
			return
		}
		q := r.URL.Query()
		after, _ := strconv.ParseInt(q.Get("after_seq"), 10, 64)
		before, _ := strconv.ParseInt(q.Get("before_seq"), 10, 64)
		limit, _ := strconv.Atoi(q.Get("limit"))
		ms, err := s.Messages(r.Context(), p, id, after, before, limit)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]any{"messages": ms})
	}))

	mux.HandleFunc("POST /v1/conversations/{id}/messages", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		id, ok := convID(w, r)
		if !ok {
			return
		}
		if !sendLimit.Allow(p.DeviceID.String()) {
			httpx.Error(w, r, apperr.RateLimited())
			return
		}
		var in SendInput
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		m, created, err := s.Send(r.Context(), p, id, in)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		status := http.StatusOK
		if created {
			status = http.StatusCreated
		}
		httpx.JSON(w, status, m)
	}))

	mux.HandleFunc("POST /v1/conversations/{id}/ack", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		id, ok := convID(w, r)
		if !ok {
			return
		}
		var in struct {
			UpToSeq int64 `json:"up_to_seq"`
		}
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		d, err := s.Ack(r.Context(), p, id, in.UpToSeq)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]int64{"delivered_seq": d})
	}))
}
