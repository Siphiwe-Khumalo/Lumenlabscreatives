package conversations

import (
	"context"
	"errors"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
)

// lockMessage locks a message row the viewer is allowed to see.
func lockMessage(ctx context.Context, tx pgx.Tx, convID uuid.UUID, seq, joinedSeq int64) (sender *uuid.UUID, msgType string, deleted bool, attachment *uuid.UUID, err error) {
	err = tx.QueryRow(ctx, `SELECT sender_account_id, msg_type, deleted_at IS NOT NULL, attachment_id FROM messages
		WHERE conversation_id = $1 AND seq = $2 AND seq >= $3 FOR UPDATE`, convID, seq, joinedSeq).Scan(&sender, &msgType, &deleted, &attachment)
	if errors.Is(err, pgx.ErrNoRows) {
		err = errMessageNotFound
	}
	return sender, msgType, deleted, attachment, err
}

func bumpRev(ctx context.Context, tx pgx.Tx, convID uuid.UUID) (int64, error) {
	var rev int64
	err := tx.QueryRow(ctx, `UPDATE conversations SET next_rev = next_rev + 1 WHERE id = $1 RETURNING next_rev - 1`, convID).Scan(&rev)
	return rev, err
}

// EditInput replaces a message's content.
type EditInput struct {
	Envelope string `json:"envelope"`
	Payload  []byte `json:"payload"`
}

// Edit replaces the content of the caller's own message within the edit window. The
// message type (text, or an attachment caption) cannot change, and nothing about the
// previous content is retained.
func (s *Service) Edit(ctx context.Context, p auth.Principal, convID uuid.UUID, seq int64, in EditInput) (Message, error) {
	typ, text, err := s.checkPayload(in.Envelope, in.Payload)
	if err != nil {
		return Message{}, err
	}
	var vo bool
	_ = s.pool.QueryRow(ctx, `SELECT view_once FROM messages WHERE conversation_id = $1 AND seq = $2`, convID, seq).Scan(&vo)
	if vo {
		return Message{}, apperr.Invalid("view_once_unsupported", "View-once messages can't be edited")
	}
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		mem, err := requireActive(ctx, tx, convID, p.AccountID, false)
		if err != nil {
			return err
		}
		var sender *uuid.UUID
		var msgType, oldTyp string
		var deleted bool
		var createdAt = s.now()
		var filename *string
		err = tx.QueryRow(ctx, `SELECT m.sender_account_id, m.msg_type, m.deleted_at IS NOT NULL, m.created_at,
			COALESCE(a.kind, 'text'), a.filename
			FROM messages m LEFT JOIN attachments a ON a.id = m.attachment_id
			WHERE m.conversation_id = $1 AND m.seq = $2 AND m.seq >= $3 FOR UPDATE OF m`, convID, seq, mem.JoinedSeq).
			Scan(&sender, &msgType, &deleted, &createdAt, &oldTyp, &filename)
		if errors.Is(err, pgx.ErrNoRows) {
			return errMessageNotFound
		}
		if err != nil {
			return err
		}
		switch {
		case sender == nil || *sender != p.AccountID || msgType != "user":
			return apperr.Forbidden("forbidden", "You can only edit your own messages")
		case deleted:
			return apperr.Conflict("message_deleted", "This message was deleted")
		case s.now().Sub(createdAt) > editWindow:
			return apperr.Conflict("edit_window_expired", "Messages can only be edited for 24 hours")
		case typ != oldTyp:
			return apperr.Invalid("type_change", "Editing cannot change the message type")
		}
		if filename != nil {
			text += " " + *filename
		}
		rev, err := bumpRev(ctx, tx, convID)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE messages SET payload = $3, size_bytes = $4, search_text = $5, edited_at = now(), rev = $6
			WHERE conversation_id = $1 AND seq = $2`, convID, seq, in.Payload, len(in.Payload), nullIfEmpty(text), rev); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `INSERT INTO message_audit (conversation_id, seq, action, actor_account_id, sender_account_id) VALUES ($1, $2, 'edit', $3, $3)`,
			convID, seq, p.AccountID)
		return err
	})
	if err != nil {
		return Message{}, err
	}
	return s.afterMessageChange(ctx, p, convID, seq)
}

// Delete deletes a message for everyone. Senders may delete their own messages; group
// owners/admins may delete any member message (moderation). The content, reactions and
// attachment bytes are erased; an audit row records who deleted what and when (no content).
// Deleting an already-deleted message is a no-op (safe to retry).
func (s *Service) Delete(ctx context.Context, p auth.Principal, convID uuid.UUID, seq int64) (Message, error) {
	var attachment *uuid.UUID
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		mem, err := requireActive(ctx, tx, convID, p.AccountID, false)
		if err != nil {
			return err
		}
		sender, msgType, deleted, att, err := lockMessage(ctx, tx, convID, seq, mem.JoinedSeq)
		if err != nil {
			return err
		}
		if deleted {
			return nil
		}
		own := sender != nil && *sender == p.AccountID
		if msgType != "user" || !(own || ((mem.Kind == "group" || mem.Kind == "channel") && mem.isAdmin())) {
			return apperr.Forbidden("forbidden", "You can't delete this message")
		}
		rev, err := bumpRev(ctx, tx, convID)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE messages SET payload = ''::bytea, size_bytes = 0, search_text = NULL, deleted_at = now(), deleted_by = $3, rev = $4
			WHERE conversation_id = $1 AND seq = $2`, convID, seq, p.AccountID, rev); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `DELETE FROM message_reactions WHERE conversation_id = $1 AND seq = $2`, convID, seq); err != nil {
			return err
		}
		attachment = att
		_, err = tx.Exec(ctx, `INSERT INTO message_audit (conversation_id, seq, action, actor_account_id, sender_account_id) VALUES ($1, $2, 'delete', $3, $4)`,
			convID, seq, p.AccountID, sender)
		return err
	})
	if err != nil {
		return Message{}, err
	}
	if attachment != nil {
		s.deleteAttachment(ctx, *attachment)
	}
	return s.afterMessageChange(ctx, p, convID, seq)
}

func (s *Service) afterMessageChange(ctx context.Context, p auth.Principal, convID uuid.UUID, seq int64) (Message, error) {
	msg, err := fetchOne(ctx, s.pool, p.AccountID, convID, seq)
	if err != nil {
		return Message{}, err
	}
	s.broadcastMessage(ctx, "message.updated", msg)
	return msg, nil
}

// ValidEmoji accepts a single emoji sequence (including skin tones, ZWJ sequences, flags
// and keycaps) and rejects text, whitespace and control characters.
func ValidEmoji(e string) bool {
	if e == "" || len(e) > 32 || !utf8.ValidString(e) || utf8.RuneCountInString(e) > 10 {
		return false
	}
	pictographic := false
	for _, r := range e {
		switch {
		case unicode.IsControl(r), unicode.IsSpace(r), unicode.IsLetter(r) && r < 0x1F000:
			return false
		case unicode.Is(unicode.So, r), unicode.Is(unicode.Me, r), r >= 0x1F000:
			pictographic = true
		case r == 0x200D, r == 0xFE0F, r == 0xFE0E, (r >= 0x1F3FB && r <= 0x1F3FF), r == '#', r == '*', (r >= '0' && r <= '9'):
		case r >= 0xE0020 && r <= 0xE007F: // tag sequences (subdivision flags)
		default:
			return false
		}
	}
	return pictographic
}

// React adds or removes the caller's emoji reaction. Each person can use each emoji once
// per message (enforced by the primary key); repeating a call is a no-op.
func (s *Service) React(ctx context.Context, p auth.Principal, convID uuid.UUID, seq int64, emoji string, add bool) (Message, error) {
	if !ValidEmoji(emoji) {
		return Message{}, apperr.Invalid("invalid_emoji", "Reactions must be a single emoji")
	}
	changed := false
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		mem, err := requireActive(ctx, tx, convID, p.AccountID, false)
		if err != nil {
			return err
		}
		_, msgType, deleted, _, err := lockMessage(ctx, tx, convID, seq, mem.JoinedSeq)
		if err != nil {
			return err
		}
		if msgType != "user" || deleted {
			return apperr.Conflict("cannot_react", "You can't react to this message")
		}
		var n int64
		if add {
			var count int
			if err := tx.QueryRow(ctx, `SELECT count(*) FROM message_reactions WHERE conversation_id = $1 AND seq = $2 AND account_id = $3`,
				convID, seq, p.AccountID).Scan(&count); err != nil {
				return err
			}
			if count >= maxReactionsPerMe {
				return apperr.Invalid("too_many_reactions", "You've reached the reaction limit for this message")
			}
			tag, err := tx.Exec(ctx, `INSERT INTO message_reactions (conversation_id, seq, account_id, emoji) VALUES ($1, $2, $3, $4) ON CONFLICT DO NOTHING`,
				convID, seq, p.AccountID, emoji)
			if err != nil {
				return err
			}
			n = tag.RowsAffected()
		} else {
			tag, err := tx.Exec(ctx, `DELETE FROM message_reactions WHERE conversation_id = $1 AND seq = $2 AND account_id = $3 AND emoji = $4`,
				convID, seq, p.AccountID, emoji)
			if err != nil {
				return err
			}
			n = tag.RowsAffected()
		}
		if n == 0 {
			return nil
		}
		changed = true
		rev, err := bumpRev(ctx, tx, convID)
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `UPDATE messages SET rev = $3 WHERE conversation_id = $1 AND seq = $2`, convID, seq, rev)
		return err
	})
	if err != nil {
		return Message{}, err
	}
	if !changed {
		return fetchOne(ctx, s.pool, p.AccountID, convID, seq)
	}
	return s.afterMessageChange(ctx, p, convID, seq)
}
