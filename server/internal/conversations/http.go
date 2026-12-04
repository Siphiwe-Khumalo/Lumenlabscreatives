package conversations

import (
	"io"
	"net/http"
	"net/url"
	"strconv"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

type handlerFn func(r *http.Request, p auth.Principal) (status int, body any, err error)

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

func pathUUID(r *http.Request, name string, notFound error) (uuid.UUID, error) {
	id, err := uuid.Parse(r.PathValue(name))
	if err != nil {
		return uuid.Nil, notFound
	}
	return id, nil
}

func pathSeq(r *http.Request) (int64, error) {
	n, err := strconv.ParseInt(r.PathValue("seq"), 10, 64)
	if err != nil || n <= 0 {
		return 0, errMessageNotFound
	}
	return n, nil
}

// Routes registers conversation endpoints (docs/API_SPECIFICATION.md).
func (s *Service) Routes(mux *http.ServeMux, a auth.Authenticator, rateLimits bool) {
	limiter := func(perMinute, burst int) *httpx.RateLimiter {
		l := httpx.NewRateLimiter(perMinute, burst)
		l.Disabled = !rateLimits
		return l
	}
	sendLimit := limiter(120, 30)   // messages per device per minute
	mutateLimit := limiter(120, 30) // edits, deletes, reactions, group changes
	uploadLimit := limiter(30, 10)
	searchLimit := limiter(30, 10)
	limited := func(l *httpx.RateLimiter, p auth.Principal) error {
		if !l.Allow(p.DeviceID.String()) {
			return apperr.RateLimited()
		}
		return nil
	}
	conv := func(r *http.Request) (uuid.UUID, error) { return pathUUID(r, "id", errNotFound) }

	mux.HandleFunc("GET /v1/conversations", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		cs, err := s.List(r.Context(), p)
		if cs == nil {
			cs = []Conversation{}
		}
		return http.StatusOK, map[string]any{"conversations": cs}, err
	}))

	mux.HandleFunc("POST /v1/conversations", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		var in struct {
			Kind      string   `json:"kind"`
			Username  string   `json:"username"`
			Title     string   `json:"title"`
			Usernames []string `json:"usernames"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		switch in.Kind {
		case "direct":
			c, err := s.CreateDirect(r.Context(), p, in.Username)
			return http.StatusOK, c, err
		case "group":
			if err := limited(mutateLimit, p); err != nil {
				return 0, nil, err
			}
			c, err := s.CreateGroup(r.Context(), p, in.Title, in.Usernames)
			return http.StatusCreated, c, err
		}
		return 0, nil, apperr.Invalid("unsupported_kind", "kind must be direct or group")
	}))

	mux.HandleFunc("GET /v1/conversations/{id}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		c, err := s.Get(r.Context(), p, id)
		return http.StatusOK, c, err
	}))

	mux.HandleFunc("PATCH /v1/conversations/{id}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		if err := limited(mutateLimit, p); err != nil {
			return 0, nil, err
		}
		var in GroupUpdate
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		c, err := s.UpdateGroup(r.Context(), p, id, in)
		return http.StatusOK, c, err
	}))

	mux.HandleFunc("POST /v1/conversations/{id}/accept", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		c, err := s.Accept(r.Context(), p, id)
		return http.StatusOK, c, err
	}))

	mux.HandleFunc("POST /v1/conversations/{id}/leave", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		return http.StatusNoContent, nil, s.Leave(r.Context(), p, id)
	}))

	mux.HandleFunc("POST /v1/conversations/{id}/members", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		if err := limited(mutateLimit, p); err != nil {
			return 0, nil, err
		}
		var in struct {
			Usernames []string `json:"usernames"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		c, err := s.AddMembers(r.Context(), p, id, in.Usernames)
		return http.StatusOK, c, err
	}))

	mux.HandleFunc("DELETE /v1/conversations/{id}/members/{account}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		target, err := pathUUID(r, "account", apperr.NotFound("That person is not in this group"))
		if err != nil {
			return 0, nil, err
		}
		return http.StatusNoContent, nil, s.RemoveMember(r.Context(), p, id, target)
	}))

	mux.HandleFunc("PATCH /v1/conversations/{id}/members/{account}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		target, err := pathUUID(r, "account", apperr.NotFound("That person is not in this group"))
		if err != nil {
			return 0, nil, err
		}
		var in struct {
			Role string `json:"role"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		c, err := s.SetRole(r.Context(), p, id, target, in.Role)
		return http.StatusOK, c, err
	}))

	mux.HandleFunc("GET /v1/conversations/{id}/messages", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		q := r.URL.Query()
		mq := MessagesQuery{ChangedAfterRev: -1}
		mq.AfterSeq, _ = strconv.ParseInt(q.Get("after_seq"), 10, 64)
		mq.BeforeSeq, _ = strconv.ParseInt(q.Get("before_seq"), 10, 64)
		if v := q.Get("changed_after_rev"); v != "" {
			if mq.ChangedAfterRev, err = strconv.ParseInt(v, 10, 64); err != nil || mq.ChangedAfterRev < 0 {
				return 0, nil, apperr.Invalid("invalid_rev", "changed_after_rev must be a non-negative integer")
			}
		}
		mq.Limit, _ = strconv.Atoi(q.Get("limit"))
		ms, err := s.Messages(r.Context(), p, id, mq)
		return http.StatusOK, map[string]any{"messages": ms}, err
	}))

	mux.HandleFunc("POST /v1/conversations/{id}/messages", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		if err := limited(sendLimit, p); err != nil {
			return 0, nil, err
		}
		var in SendInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		m, created, err := s.Send(r.Context(), p, id, in)
		if created {
			return http.StatusCreated, m, err
		}
		return http.StatusOK, m, err
	}))

	mux.HandleFunc("GET /v1/conversations/{id}/messages/{seq}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		seq, err := pathSeq(r)
		if err != nil {
			return 0, nil, err
		}
		m, err := s.Message(r.Context(), p, id, seq)
		return http.StatusOK, m, err
	}))

	mux.HandleFunc("PATCH /v1/conversations/{id}/messages/{seq}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		seq, err := pathSeq(r)
		if err != nil {
			return 0, nil, err
		}
		if err := limited(mutateLimit, p); err != nil {
			return 0, nil, err
		}
		var in EditInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		m, err := s.Edit(r.Context(), p, id, seq, in)
		return http.StatusOK, m, err
	}))

	mux.HandleFunc("DELETE /v1/conversations/{id}/messages/{seq}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		seq, err := pathSeq(r)
		if err != nil {
			return 0, nil, err
		}
		if err := limited(mutateLimit, p); err != nil {
			return 0, nil, err
		}
		m, err := s.Delete(r.Context(), p, id, seq)
		return http.StatusOK, m, err
	}))

	react := func(add bool) handlerFn {
		return func(r *http.Request, p auth.Principal) (int, any, error) {
			id, err := conv(r)
			if err != nil {
				return 0, nil, err
			}
			seq, err := pathSeq(r)
			if err != nil {
				return 0, nil, err
			}
			if err := limited(mutateLimit, p); err != nil {
				return 0, nil, err
			}
			m, err := s.React(r.Context(), p, id, seq, r.PathValue("emoji"), add)
			return http.StatusOK, m, err
		}
	}
	mux.HandleFunc("PUT /v1/conversations/{id}/messages/{seq}/reactions/{emoji}", route(a, react(true)))
	mux.HandleFunc("DELETE /v1/conversations/{id}/messages/{seq}/reactions/{emoji}", route(a, react(false)))

	upTo := func(r *http.Request) (int64, error) {
		var in struct {
			UpToSeq int64 `json:"up_to_seq"`
		}
		err := httpx.Decode(nil, r, &in)
		return in.UpToSeq, err
	}
	mux.HandleFunc("POST /v1/conversations/{id}/ack", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		n, err := upTo(r)
		if err != nil {
			return 0, nil, err
		}
		d, err := s.Ack(r.Context(), p, id, n)
		return http.StatusOK, map[string]int64{"delivered_seq": d}, err
	}))

	mux.HandleFunc("POST /v1/conversations/{id}/read", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		n, err := upTo(r)
		if err != nil {
			return 0, nil, err
		}
		rs, err := s.MarkRead(r.Context(), p, id, n)
		return http.StatusOK, map[string]int64{"read_seq": rs}, err
	}))

	mux.HandleFunc("POST /v1/conversations/{id}/search", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		if err := limited(searchLimit, p); err != nil {
			return 0, nil, err
		}
		var in struct {
			Query string `json:"query"`
			Limit int    `json:"limit"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		ms, err := s.Search(r.Context(), p, id, in.Query, in.Limit)
		return http.StatusOK, map[string]any{"messages": ms}, err
	}))

	// Upload: raw request body; ?kind=image|file|voice[&purpose=avatar];
	// X-Pingo-Filename (percent-encoded) for documents; X-Pingo-Duration-Ms for voice notes.
	mux.HandleFunc("POST /v1/conversations/{id}/attachments", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		if err := limited(uploadLimit, p); err != nil {
			return 0, nil, err
		}
		in := UploadInput{Kind: r.URL.Query().Get("kind"), Purpose: r.URL.Query().Get("purpose")}
		if in.Filename, err = url.PathUnescape(r.Header.Get("X-Pingo-Filename")); err != nil {
			return 0, nil, apperr.Invalid("invalid_filename", "Invalid file name")
		}
		if d := r.Header.Get("X-Pingo-Duration-Ms"); d != "" {
			in.DurationMs, _ = strconv.Atoi(d)
		}
		limit := int64(s.MaxUploadFor(in.Kind))
		if r.ContentLength > limit {
			return 0, nil, apperr.TooLarge("The file is too large")
		}
		in.Data, err = io.ReadAll(io.LimitReader(r.Body, limit+1))
		if err != nil {
			return 0, nil, apperr.BadRequest("Upload was interrupted")
		}
		if int64(len(in.Data)) > limit {
			return 0, nil, apperr.TooLarge("The file is too large")
		}
		info, err := s.Upload(r.Context(), p, id, in)
		return http.StatusCreated, info, err
	}))

	download := func(preview bool) http.HandlerFunc {
		return auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
			id, err := pathUUID(r, "id", errAttachmentNotFound)
			if err != nil {
				httpx.Error(w, r, err)
				return
			}
			d, err := s.OpenAttachment(r.Context(), p, id, preview)
			if err != nil {
				httpx.Error(w, r, err)
				return
			}
			defer d.Body.Close()
			h := w.Header()
			h.Set("Content-Type", d.Mime)
			h.Set("X-Content-Type-Options", "nosniff")
			h.Set("Content-Security-Policy", "default-src 'none'; sandbox")
			h.Set("Cache-Control", "private, max-age=86400")
			if d.Kind == "file" && !preview {
				h.Set("Content-Disposition", "attachment; filename*=UTF-8''"+url.PathEscape(d.Filename))
			} else {
				h.Set("Content-Disposition", "inline")
			}
			http.ServeContent(w, r, "", d.CreatedAt, d.Body)
		})
	}
	mux.HandleFunc("GET /v1/attachments/{id}", download(false))
	mux.HandleFunc("GET /v1/attachments/{id}/preview", download(true))
}
