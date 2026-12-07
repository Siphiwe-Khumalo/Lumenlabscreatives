package studio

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

func pid(r *http.Request, name string) (uuid.UUID, error) {
	id, err := uuid.Parse(r.PathValue(name))
	if err != nil {
		return uuid.Nil, errNF
	}
	return id, nil
}

// Routes registers the Studio API.
func (s *Service) Routes(mux *http.ServeMux, a auth.Authenticator, rateLimits bool) {
	lim := httpx.NewRateLimiter(120, 40)
	heavy := httpx.NewRateLimiter(20, 5) // FFmpeg clips, GIF provider calls
	lim.Disabled, heavy.Disabled = !rateLimits, !rateLimits
	w := func(l *httpx.RateLimiter, fn func(r *http.Request, p auth.Principal) (int, any, error)) http.HandlerFunc {
		return route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
			if r.Method != http.MethodGet && !l.Allow(p.DeviceID.String()) {
				return 0, nil, apperr.RateLimited()
			}
			if r.Method == http.MethodGet && l == heavy && !l.Allow(p.DeviceID.String()) {
				return 0, nil, apperr.RateLimited()
			}
			return fn(r, p)
		})
	}
	withID := func(name string, fn func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error)) func(r *http.Request, p auth.Principal) (int, any, error) {
		return func(r *http.Request, p auth.Principal) (int, any, error) {
			id, err := pid(r, name)
			if err != nil {
				return 0, nil, err
			}
			return fn(r, p, id)
		}
	}
	mux.HandleFunc("GET /v1/studio", w(lim, func(r *http.Request, p auth.Principal) (int, any, error) {
		lib, err := s.Library(r.Context(), p)
		return 200, lib, err
	}))
	mux.HandleFunc("POST /v1/studio/items", w(lim, func(r *http.Request, p auth.Principal) (int, any, error) {
		var in CreateInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		it, err := s.Create(r.Context(), p, in)
		return 201, it, err
	}))
	mux.HandleFunc("PATCH /v1/studio/items/{id}", w(lim, withID("id", func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		var in UpdateInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 204, nil, s.Update(r.Context(), p, id, in)
	})))
	mux.HandleFunc("DELETE /v1/studio/items/{id}", w(lim, withID("id", func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		return 204, nil, s.Delete(r.Context(), p, id)
	})))
	mux.HandleFunc("POST /v1/studio/clips", w(heavy, func(r *http.Request, p auth.Principal) (int, any, error) {
		var in ClipRequest
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		it, err := s.Clip(r.Context(), p, in)
		return 201, it, err
	}))
	mux.HandleFunc("POST /v1/studio/packs", w(lim, func(r *http.Request, p auth.Principal) (int, any, error) {
		var in struct{ Name string }
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		pk, err := s.CreatePack(r.Context(), p, in.Name)
		return 201, pk, err
	}))
	mux.HandleFunc("PATCH /v1/studio/packs/{id}", w(lim, withID("id", func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		var in PackInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		return 204, nil, s.UpdatePack(r.Context(), p, id, in)
	})))
	mux.HandleFunc("DELETE /v1/studio/packs/{id}", w(lim, withID("id", func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		return 204, nil, s.DeletePack(r.Context(), p, id)
	})))
	packItem := func(add bool) http.HandlerFunc {
		return w(lim, withID("id", func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
			item, err := pid(r, "item")
			if err != nil {
				return 0, nil, err
			}
			return 204, nil, s.SetPackItem(r.Context(), p, id, item, add)
		}))
	}
	mux.HandleFunc("PUT /v1/studio/packs/{id}/items/{item}", packItem(true))
	mux.HandleFunc("DELETE /v1/studio/packs/{id}/items/{item}", packItem(false))
	mux.HandleFunc("POST /v1/studio/send", w(lim, func(r *http.Request, p auth.Principal) (int, any, error) {
		var in struct {
			ConversationID uuid.UUID `json:"conversation_id"`
			ItemID         uuid.UUID `json:"item_id"`
			ClientMsgID    uuid.UUID `json:"client_msg_id"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		m, err := s.SendItem(r.Context(), p, in.ConversationID, in.ItemID, in.ClientMsgID)
		return 201, m, err
	}))
	mux.HandleFunc("POST /v1/studio/share", w(lim, func(r *http.Request, p auth.Principal) (int, any, error) {
		var in ShareInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		m, err := s.Share(r.Context(), p, in)
		return 201, m, err
	}))
	mux.HandleFunc("GET /v1/studio/shared", w(lim, func(r *http.Request, p auth.Principal) (int, any, error) {
		sh, err := s.Shared(r.Context(), p)
		return 200, map[string]any{"shares": sh}, err
	}))
	mux.HandleFunc("GET /v1/studio/shares/{id}", w(lim, withID("id", func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		pv, err := s.Preview(r.Context(), p, id)
		return 200, pv, err
	})))
	mux.HandleFunc("POST /v1/studio/shares/{id}/save", w(lim, withID("id", func(r *http.Request, p auth.Principal, id uuid.UUID) (int, any, error) {
		pv, err := s.Save(r.Context(), p, id)
		return 201, pv, err
	})))
	mux.HandleFunc("GET /v1/gifs/search", w(heavy, func(r *http.Request, p auth.Principal) (int, any, error) {
		res, err := s.SearchGIFs(r.Context(), r.URL.Query().Get("q"))
		return 200, map[string]any{"gifs": res, "provider": s.providerName()}, err
	}))
	mux.HandleFunc("POST /v1/gifs/import", w(heavy, func(r *http.Request, p auth.Principal) (int, any, error) {
		var in struct{ ID string }
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		it, err := s.ImportGIF(r.Context(), p, in.ID)
		return 201, it, err
	}))
}

func (s *Service) providerName() string {
	if s.gifs == nil {
		return ""
	}
	return s.gifs.Name()
}
