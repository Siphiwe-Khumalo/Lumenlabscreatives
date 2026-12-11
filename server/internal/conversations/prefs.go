package conversations

import (
	"context"
	"net/http"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
	"pingo/server/internal/httpx"
)

// Per-person chat settings from the long-press menu. They change only the caller's own view:
// other members never see that you pinned, muted, marked unread or deleted a chat.

const maxPins = 3

// PrefsInput changes one or more settings; absent fields are left alone.
type PrefsInput struct {
	Pinned       *bool   `json:"pinned"`
	Mute         *string `json:"mute"` // "8h" | "1w" | "always" | "off"
	MarkedUnread *bool   `json:"marked_unread"`
}

var errTooManyPins = apperr.Invalid("too_many_pins", "You can pin up to 3 chats")

// SetPrefs applies the caller's chat settings and refreshes the caller's other devices.
func (s *Service) SetPrefs(ctx context.Context, p auth.Principal, convID uuid.UUID, in PrefsInput) error {
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := requireMember(ctx, tx, convID, p.AccountID, true); err != nil {
			return err
		}
		if in.Pinned != nil {
			if *in.Pinned {
				var n int
				if err := tx.QueryRow(ctx, `SELECT count(*) FROM conversation_members WHERE account_id = $1 AND pinned_at IS NOT NULL
					AND conversation_id <> $2 AND state IN ('active','requested')`, p.AccountID, convID).Scan(&n); err != nil {
					return err
				}
				if n >= maxPins {
					return errTooManyPins
				}
				if _, err := tx.Exec(ctx, `UPDATE conversation_members SET pinned_at = COALESCE(pinned_at, now())
					WHERE conversation_id = $1 AND account_id = $2`, convID, p.AccountID); err != nil {
					return err
				}
			} else if _, err := tx.Exec(ctx, `UPDATE conversation_members SET pinned_at = NULL WHERE conversation_id = $1 AND account_id = $2`, convID, p.AccountID); err != nil {
				return err
			}
		}
		if in.Mute != nil {
			var until any
			switch *in.Mute {
			case "8h":
				until = time.Now().Add(8 * time.Hour)
			case "1w":
				until = time.Now().Add(7 * 24 * time.Hour)
			case "always":
				until = "infinity"
			case "off":
				until = nil
			default:
				return apperr.Invalid("invalid_mute", `mute must be "8h", "1w", "always" or "off"`)
			}
			if _, err := tx.Exec(ctx, `UPDATE conversation_members SET muted_until = $3::timestamptz WHERE conversation_id = $1 AND account_id = $2`,
				convID, p.AccountID, until); err != nil {
				return err
			}
		}
		if in.MarkedUnread != nil {
			if _, err := tx.Exec(ctx, `UPDATE conversation_members SET marked_unread = $3 WHERE conversation_id = $1 AND account_id = $2`,
				convID, p.AccountID, *in.MarkedUnread); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		return err
	}
	s.notify.Notify([]uuid.UUID{p.AccountID}, map[string]any{"type": "conversation.updated", "conversation_id": convID})
	return nil
}

// Clear deletes the chat for the caller only: their history now starts after the newest
// message, and the chat is hidden from their list until someone sends a new one.
// Other members keep their copy.
func (s *Service) Clear(ctx context.Context, p auth.Principal, convID uuid.UUID) error {
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := requireMember(ctx, tx, convID, p.AccountID, true); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `UPDATE conversation_members me SET joined_seq = c.next_seq, read_seq = c.next_seq - 1,
			cleared = true, marked_unread = false, pinned_at = NULL
			FROM conversations c WHERE c.id = me.conversation_id AND me.conversation_id = $1 AND me.account_id = $2`, convID, p.AccountID)
		return err
	})
	if err != nil {
		return err
	}
	s.notify.Notify([]uuid.UUID{p.AccountID}, map[string]any{"type": "conversation.cleared", "conversation_id": convID})
	return nil
}

// MutedMembers lists who has muted the conversation right now (push notifications skip them;
// the message still arrives in the app).
func (s *Service) MutedMembers(ctx context.Context, convID uuid.UUID) map[uuid.UUID]bool {
	out := map[uuid.UUID]bool{}
	rows, err := s.pool.Query(ctx, `SELECT account_id FROM conversation_members WHERE conversation_id = $1 AND muted_until > now()`, convID)
	if err != nil {
		return out
	}
	defer rows.Close()
	for rows.Next() {
		var id uuid.UUID
		if rows.Scan(&id) == nil {
			out[id] = true
		}
	}
	return out
}

func (s *Service) prefsRoutes(mux *http.ServeMux, a auth.Authenticator) {
	mux.HandleFunc("PUT /v1/conversations/{id}/prefs", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := pathUUID(r, "id", errNotFound)
		if err != nil {
			return 0, nil, err
		}
		var in PrefsInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		if err := s.SetPrefs(r.Context(), p, id, in); err != nil {
			return 0, nil, err
		}
		c, err := s.Get(r.Context(), p, id)
		return http.StatusOK, c, err
	}))
	mux.HandleFunc("POST /v1/conversations/{id}/clear", route(a, func(r *http.Request, p auth.Principal) (int, any, error) {
		id, err := pathUUID(r, "id", errNotFound)
		if err != nil {
			return 0, nil, err
		}
		return http.StatusNoContent, nil, s.Clear(r.Context(), p, id)
	}))
}
