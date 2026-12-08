package conversations

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"regexp"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
)

// Group invite links: an unguessable code (128 random bits) that lets anyone with a Pingo
// account join the group. Admins share it and can reset it, which kills the old link.

var (
	inviteRe      = regexp.MustCompile(`^[A-Za-z0-9_-]{10,32}$`)
	errInviteGone = apperr.NotFound("This invite link is no longer valid. Ask an admin for a new one.")
)

func newInviteCode() string {
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	return base64.RawURLEncoding.EncodeToString(b)
}

func (s *Service) requireGroupAdmin(ctx context.Context, q querier, p auth.Principal, convID uuid.UUID) error {
	mem, err := requireActive(ctx, q, convID, p.AccountID, false)
	if err != nil {
		return err
	}
	if mem.Kind != "group" {
		return apperr.Invalid("not_a_group", "Only groups have invite links")
	}
	if !mem.isAdmin() {
		return apperr.Forbidden("forbidden", "Only group admins can share the invite link")
	}
	return nil
}

// InviteCode returns the group's live invite code, creating one if needed (admins only).
// reset=true revokes the current link first.
func (s *Service) InviteCode(ctx context.Context, p auth.Principal, convID uuid.UUID, reset bool) (string, error) {
	var code string
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if err := s.requireGroupAdmin(ctx, tx, p, convID); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `SELECT 1 FROM conversations WHERE id = $1 FOR UPDATE`, convID); err != nil {
			return err
		}
		if reset {
			if _, err := tx.Exec(ctx, `UPDATE group_invites SET revoked_at = now() WHERE conversation_id = $1 AND revoked_at IS NULL`, convID); err != nil {
				return err
			}
		}
		err := tx.QueryRow(ctx, `SELECT code FROM group_invites WHERE conversation_id = $1 AND revoked_at IS NULL`, convID).Scan(&code)
		if errors.Is(err, pgx.ErrNoRows) {
			code = newInviteCode()
			_, err = tx.Exec(ctx, `INSERT INTO group_invites (code, conversation_id, created_by) VALUES ($1, $2, $3)`, code, convID, p.AccountID)
		}
		return err
	})
	return code, err
}

// RevokeInvite turns the group's link off (admins only).
func (s *Service) RevokeInvite(ctx context.Context, p auth.Principal, convID uuid.UUID) error {
	if err := s.requireGroupAdmin(ctx, s.pool, p, convID); err != nil {
		return err
	}
	_, err := s.pool.Exec(ctx, `UPDATE group_invites SET revoked_at = now() WHERE conversation_id = $1 AND revoked_at IS NULL`, convID)
	return err
}

// InvitePreview is what someone sees before joining.
type InvitePreview struct {
	ConversationID uuid.UUID `json:"conversation_id"`
	Title          string    `json:"title"`
	MemberCount    int       `json:"member_count"`
	AlreadyMember  bool      `json:"already_member"`
}

func (s *Service) inviteGroup(ctx context.Context, q querier, code string) (uuid.UUID, error) {
	if !inviteRe.MatchString(code) {
		return uuid.Nil, errInviteGone
	}
	var id uuid.UUID
	err := q.QueryRow(ctx, `SELECT i.conversation_id FROM group_invites i JOIN conversations c ON c.id = i.conversation_id
		WHERE i.code = $1 AND i.revoked_at IS NULL AND c.kind = 'group'`, code).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return id, errInviteGone
	}
	return id, err
}

// PreviewInvite shows the group's name and size (no member list until you join).
func (s *Service) PreviewInvite(ctx context.Context, p auth.Principal, code string) (InvitePreview, error) {
	id, err := s.inviteGroup(ctx, s.pool, code)
	if err != nil {
		return InvitePreview{}, err
	}
	out := InvitePreview{ConversationID: id}
	err = s.pool.QueryRow(ctx, `SELECT COALESCE(c.title, ''),
		(SELECT count(*) FROM conversation_members m WHERE m.conversation_id = c.id AND m.state = 'active'),
		EXISTS (SELECT 1 FROM conversation_members m WHERE m.conversation_id = c.id AND m.account_id = $2 AND m.state = 'active')
		FROM conversations c WHERE c.id = $1`, id, p.AccountID).Scan(&out.Title, &out.MemberCount, &out.AlreadyMember)
	return out, err
}

// JoinByInvite adds the caller to the group as an active member.
func (s *Service) JoinByInvite(ctx context.Context, p auth.Principal, code string) (Conversation, error) {
	var convID uuid.UUID
	var seq int64
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		var err error
		convID, err = s.inviteGroup(ctx, tx, code)
		if err != nil {
			return err
		}
		var nextSeq int64
		if err := tx.QueryRow(ctx, `SELECT next_seq FROM conversations WHERE id = $1 FOR UPDATE`, convID).Scan(&nextSeq); err != nil {
			return err
		}
		tag, err := tx.Exec(ctx, `INSERT INTO conversation_members (conversation_id, account_id, role, state, joined_seq)
			VALUES ($1, $2, 'member', 'active', $3)
			ON CONFLICT (conversation_id, account_id) DO UPDATE
			  SET state = 'active', role = 'member', joined_seq = EXCLUDED.joined_seq, read_seq = 0, joined_at = now(), left_at = NULL
			  WHERE conversation_members.state IN ('left','removed','requested')`, convID, p.AccountID, nextSeq)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return nil // already a member
		}
		var count int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM conversation_members WHERE conversation_id = $1 AND state IN ('active','requested')`, convID).Scan(&count); err != nil {
			return err
		}
		if count > maxGroupMembers {
			return apperr.Invalid("too_many_members", "This group is full (256 people)")
		}
		seq, err = insertSystem(ctx, tx, p, convID, "joined_via_link", map[string]any{"targets": []uuid.UUID{p.AccountID}})
		return err
	})
	if err != nil {
		return Conversation{}, err
	}
	if seq > 0 {
		s.afterGroupChange(ctx, p, convID, seq)
	}
	return s.Get(ctx, p, convID)
}
