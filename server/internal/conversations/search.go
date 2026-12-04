package conversations

import (
	"context"
	"strings"
	"unicode/utf8"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
)

// Search finds messages in one conversation the caller belongs to, newest first.
// It only ever searches within that conversation and within the caller's visible history
// (seq >= joined_seq); deleted messages and system messages are excluded.
//
// Server-side search exists only because messages are still plain-v0 (ADR-022). With
// MLS it moves on-device (ADR-017). Queries arrive in a POST body so they never appear in
// URLs or access logs.
func (s *Service) Search(ctx context.Context, p auth.Principal, convID uuid.UUID, query string, limit int) ([]Message, error) {
	query = strings.TrimSpace(query)
	if n := utf8.RuneCountInString(query); n < 2 || n > 100 {
		return nil, apperr.Invalid("invalid_query", "Search for 2–100 characters")
	}
	if limit <= 0 || limit > 100 {
		limit = 50
	}
	if _, err := requireMember(ctx, s.pool, convID, p.AccountID, false); err != nil {
		return nil, err
	}
	pattern := "%" + strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(query) + "%"
	return fetch(ctx, s.pool, `SELECT `+msgCols+msgFrom(`m.conversation_id = $2 AND m.deleted_at IS NULL AND m.msg_type = 'user'
		AND m.search_text ILIKE $3 ESCAPE '\'`)+` ORDER BY m.seq DESC LIMIT $4`, p.AccountID, convID, pattern, limit)
}
