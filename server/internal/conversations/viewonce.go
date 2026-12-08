package conversations

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
)

const (
	viewOnceWindow = 2 * time.Minute     // the opener may load the media for this long
	viewOnceMaxAge = 14 * 24 * time.Hour // unopened view-once messages are erased after this
)

// OpenedViewOnce is the one-time content of a view-once message.
type OpenedViewOnce struct {
	Payload    []byte          `json:"payload"`
	Attachment *AttachmentInfo `json:"attachment,omitempty"`
}

// OpenViewOnce reveals a view-once message to a recipient exactly once. The sender can't reopen
// it, a second open is refused, and media can be fetched only within a short window after opening.
func (s *Service) OpenViewOnce(ctx context.Context, p auth.Principal, convID uuid.UUID, seq int64) (OpenedViewOnce, error) {
	mem, err := requireMember(ctx, s.pool, convID, p.AccountID, false)
	if err != nil {
		return OpenedViewOnce{}, err
	}
	var out OpenedViewOnce
	var sender *uuid.UUID
	var viewOnce bool
	var deleted bool
	var attID *uuid.UUID
	err = s.pool.QueryRow(ctx, `SELECT sender_account_id, view_once, deleted_at IS NOT NULL, payload, attachment_id FROM messages
		WHERE conversation_id = $1 AND seq = $2 AND seq >= $3 AND msg_type = 'user'`, convID, seq, mem.JoinedSeq).
		Scan(&sender, &viewOnce, &deleted, &out.Payload, &attID)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && (!viewOnce || deleted)) {
		return out, apperr.NotFound("Message not found")
	}
	if err != nil {
		return out, err
	}
	if sender != nil && *sender == p.AccountID {
		return out, apperr.Forbidden("view_once_sender", "View-once messages can't be reopened by the sender")
	}
	if len(out.Payload) == 0 {
		return out, &apperr.Error{Status: 410, Code: "view_once_gone", Detail: "This view-once message is no longer available"}
	}
	tag, err := s.pool.Exec(ctx, `INSERT INTO message_views (conversation_id, seq, account_id) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`,
		convID, seq, p.AccountID)
	if err != nil {
		return out, err
	}
	if tag.RowsAffected() == 0 {
		return OpenedViewOnce{}, &apperr.Error{Status: 410, Code: "view_once_opened", Detail: "You already opened this view-once message"}
	}
	if attID != nil {
		m, err := s.attachmentInfos(ctx, []uuid.UUID{*attID}, "")
		if err == nil {
			if a, ok := m[*attID]; ok {
				out.Attachment = &a
			}
		}
	}
	ids, _ := s.memberAccounts(ctx, convID)
	s.notify.Notify(ids, map[string]any{"type": "message.opened", "conversation_id": convID, "seq": seq, "account_id": p.AccountID})
	return out, nil
}

// viewOnceMediaAllowed: view-once media is downloadable only by a recipient who opened the
// message within the last viewOnceWindow (never by the sender, never again later).
func (s *Service) viewOnceMediaAllowed(ctx context.Context, viewer, attachmentID uuid.UUID) (isViewOnce, ok bool) {
	var convID uuid.UUID
	var seq int64
	err := s.pool.QueryRow(ctx, `SELECT conversation_id, seq FROM messages WHERE attachment_id = $1 AND view_once`, attachmentID).Scan(&convID, &seq)
	if err != nil {
		return false, false
	}
	var recent bool
	_ = s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM message_views WHERE conversation_id = $1 AND seq = $2 AND account_id = $3 AND viewed_at > $4)`,
		convID, seq, viewer, s.now().Add(-viewOnceWindow)).Scan(&recent)
	return true, recent
}

// PurgeViewOnce erases view-once content once every recipient has opened it (after the viewing
// window), or when it is older than viewOnceMaxAge. The message stays as "View once · Opened".
func (s *Service) PurgeViewOnce(ctx context.Context) (int, error) {
	rows, err := s.pool.Query(ctx, `SELECT m.conversation_id, m.seq, m.attachment_id FROM messages m
		WHERE m.view_once AND m.deleted_at IS NULL AND octet_length(m.payload) > 0 AND (
		  m.created_at < $1 OR (
		    EXISTS (SELECT 1 FROM message_views v WHERE v.conversation_id = m.conversation_id AND v.seq = m.seq)
		    AND NOT EXISTS (SELECT 1 FROM message_views v WHERE v.conversation_id = m.conversation_id AND v.seq = m.seq AND v.viewed_at > $2)
		    AND NOT EXISTS (
		      SELECT 1 FROM conversation_members cm
		      WHERE cm.conversation_id = m.conversation_id AND cm.state = 'active' AND cm.joined_seq <= m.seq
		        AND cm.account_id IS DISTINCT FROM m.sender_account_id
		        AND NOT EXISTS (SELECT 1 FROM message_views v WHERE v.conversation_id = m.conversation_id AND v.seq = m.seq AND v.account_id = cm.account_id))))
		LIMIT 500`, s.now().Add(-viewOnceMaxAge), s.now().Add(-viewOnceWindow))
	if err != nil {
		return 0, err
	}
	type row struct {
		conv uuid.UUID
		seq  int64
		att  *uuid.UUID
	}
	list, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (row, error) {
		var x row
		return x, r.Scan(&x.conv, &x.seq, &x.att)
	})
	if err != nil {
		return 0, err
	}
	for _, x := range list {
		if _, err := s.pool.Exec(ctx, `UPDATE messages SET payload = '\x'::bytea, search_text = NULL WHERE conversation_id = $1 AND seq = $2`, x.conv, x.seq); err != nil {
			continue
		}
		if x.att != nil {
			s.deleteAttachment(ctx, *x.att)
		}
	}
	return len(list), nil
}
