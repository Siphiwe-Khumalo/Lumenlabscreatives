package conversations

import (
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

// uploadParams reads the single-request upload parameters.
func uploadParams(r *http.Request) (UploadInput, error) {
	q := r.URL.Query()
	in := UploadInput{Kind: q.Get("kind"), Purpose: q.Get("purpose"), Quality: q.Get("quality")}
	var err error
	if in.Filename, err = url.PathUnescape(r.Header.Get("X-Pingo-Filename")); err != nil {
		return in, apperr.Invalid("invalid_filename", "Invalid file name")
	}
	if d := r.Header.Get("X-Pingo-Duration-Ms"); d != "" {
		in.DurationMs, _ = strconv.Atoi(d)
	}
	return in, nil
}

func extFor(mime string) string {
	switch mime {
	case "image/jpeg":
		return ".jpg"
	case "image/png":
		return ".png"
	case "image/webp":
		return ".webp"
	case "image/gif":
		return ".gif"
	case "video/mp4":
		return ".mp4"
	case "video/quicktime":
		return ".mov"
	case "video/webm":
		return ".webm"
	}
	return ""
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
	s.prefsRoutes(mux, a)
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
	s.commentRoutes(mux, a, mutateLimit)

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

	mux.HandleFunc("POST /v1/conversations/{id}/invite", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		if err := limited(mutateLimit, p); err != nil {
			return 0, nil, err
		}
		code, err := s.InviteCode(r.Context(), p, id, r.URL.Query().Get("reset") == "1")
		return http.StatusOK, map[string]any{"code": code}, err
	}))
	mux.HandleFunc("DELETE /v1/conversations/{id}/invite", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		return http.StatusNoContent, nil, s.RevokeInvite(r.Context(), p, id)
	}))
	mux.HandleFunc("GET /v1/invites/{code}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		if err := limited(mutateLimit, p); err != nil { // stops code guessing
			return 0, nil, err
		}
		v, err := s.PreviewInvite(r.Context(), p, r.PathValue("code"))
		return http.StatusOK, v, err
	}))
	mux.HandleFunc("POST /v1/invites/{code}/join", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		if err := limited(mutateLimit, p); err != nil {
			return 0, nil, err
		}
		c, err := s.JoinByInvite(r.Context(), p, r.PathValue("code"))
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

	mux.HandleFunc("POST /v1/conversations/{id}/messages/{seq}/forward", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		seq, err := pathSeq(r)
		if err != nil {
			return 0, nil, err
		}
		var in struct {
			To          uuid.UUID `json:"to_conversation_id"`
			ClientMsgID uuid.UUID `json:"client_msg_id"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		m, err := s.Forward(r.Context(), p, id, seq, in.To, in.ClientMsgID)
		return http.StatusCreated, m, err
	}))

	mux.HandleFunc("POST /v1/conversations/{id}/messages/{seq}/open", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		seq, err := pathSeq(r)
		if err != nil {
			return 0, nil, err
		}
		out, err := s.OpenViewOnce(r.Context(), p, id, seq)
		return 200, out, err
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

	// Upload in one request: raw body; ?kind=image|video|file|voice[&purpose=avatar|status][&quality=hd|original];
	// X-Pingo-Filename (percent-encoded) for documents; X-Pingo-Duration-Ms for voice notes and
	// WebM videos. Files larger than SingleRequestMax must use resumable sessions (/v1/uploads).
	single := func(r *http.Request, p auth.Principal, convID *uuid.UUID) (int, any, error) {
		if err := limited(uploadLimit, p); err != nil {
			return 0, nil, err
		}
		in, err := uploadParams(r)
		if err != nil {
			return 0, nil, err
		}
		if err := s.checkUploadTarget(r.Context(), p, convID, &in); err != nil {
			return 0, nil, err
		}
		limit := min(s.MaxUploadFor(in.Kind), SingleRequestMax)
		if r.ContentLength > limit {
			return 0, nil, apperr.TooLarge("The file is too large for a single request; use a resumable upload")
		}
		if in.StagedPath, err = s.StageFrom(r.Body, limit); err != nil {
			return 0, nil, err
		}
		info, err := s.Upload(r.Context(), p, convID, in)
		return http.StatusCreated, info, err
	}
	mux.HandleFunc("POST /v1/conversations/{id}/attachments", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := conv(r)
		if err != nil {
			return 0, nil, err
		}
		return single(r, p, &id)
	}))
	mux.HandleFunc("POST /v1/attachments", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		return single(r, p, nil) // purpose=status: media for a status update
	}))

	// Resumable uploads (ADR-024).
	sessionID := func(r *http.Request) (uuid.UUID, error) { return pathUUID(r, "id", errSessionNotFound) }
	mux.HandleFunc("POST /v1/uploads", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		if err := limited(uploadLimit, p); err != nil {
			return 0, nil, err
		}
		var in struct {
			ConversationID *uuid.UUID `json:"conversation_id"`
			Kind           string     `json:"kind"`
			Purpose        string     `json:"purpose"`
			Quality        string     `json:"quality"`
			Filename       string     `json:"filename"`
			DurationMs     int        `json:"duration_ms"`
			SizeBytes      int64      `json:"size_bytes"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		us, err := s.CreateUploadSession(r.Context(), p, in.ConversationID, UploadInput{Kind: in.Kind, Purpose: in.Purpose,
			Quality: in.Quality, Filename: in.Filename, DurationMs: in.DurationMs}, in.SizeBytes)
		return http.StatusCreated, us, err
	}))
	mux.HandleFunc("GET /v1/uploads/{id}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := sessionID(r)
		if err != nil {
			return 0, nil, err
		}
		us, err := s.UploadSessionState(r.Context(), p, id)
		return http.StatusOK, us, err
	}))
	mux.HandleFunc("PUT /v1/uploads/{id}", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := sessionID(r)
		if err != nil {
			return 0, nil, err
		}
		offset, err := strconv.ParseInt(r.Header.Get("Upload-Offset"), 10, 64)
		if err != nil || offset < 0 {
			return 0, nil, apperr.BadRequest("Upload-Offset header is required")
		}
		if r.ContentLength > MaxChunkBytes {
			return 0, nil, apperr.TooLarge("Chunk too large")
		}
		us, err := s.PutUploadChunk(r.Context(), p, id, offset, r.Body)
		return http.StatusOK, us, err
	}))
	mux.HandleFunc("POST /v1/uploads/{id}/complete", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := sessionID(r)
		if err != nil {
			return 0, nil, err
		}
		info, err := s.CompleteUploadSession(r.Context(), p, id)
		return http.StatusCreated, info, err
	}))

	download := func(v Variant) http.HandlerFunc {
		return auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
			id, err := pathUUID(r, "id", errAttachmentNotFound)
			if err != nil {
				httpx.Error(w, r, err)
				return
			}
			d, err := s.OpenAttachment(r.Context(), p, id, v)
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
			if (d.Kind == "file" && v == VariantDelivery) || v == VariantOriginal {
				name := d.Filename
				if name == "" {
					name = "pingo-" + id.String()[:8] + extFor(d.Mime)
				}
				h.Set("Content-Disposition", "attachment; filename*=UTF-8''"+url.PathEscape(name))
			} else {
				h.Set("Content-Disposition", "inline")
			}
			http.ServeContent(w, r, "", d.CreatedAt, d.Body) // supports Range (video streaming, resumable downloads)
		})
	}
	mux.HandleFunc("GET /v1/attachments/{id}", download(VariantDelivery))
	mux.HandleFunc("GET /v1/attachments/{id}/preview", download(VariantPreview))
	mux.HandleFunc("GET /v1/attachments/{id}/original", download(VariantOriginal))
	mux.HandleFunc("GET /v1/attachments/{id}/low", download(VariantLow))
}
