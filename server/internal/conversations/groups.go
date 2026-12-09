package conversations

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
)

// Group permissions (enforced here, never only in the client):
//
//	owner  – everything an admin can do; can demote/remove admins; cannot be removed.
//	admin  – rename, change photo, add/remove members, promote members, delete any message.
//	member – send, react, reply, edit/delete own messages, leave.
//
// Added people receive an invitation (state "requested"): they can read history from the
// point they were added, and accept (or post) to join, or decline (leave).

func validTitle(t string) (string, error) {
	t = strings.TrimSpace(t)
	if t == "" || utf8.RuneCountInString(t) > 80 {
		return "", apperr.Invalid("invalid_title", "Group name must be 1–80 characters")
	}
	return t, nil
}

// insertSystem appends a server-generated system message (membership/title changes) so the
// change appears in history and syncs through the same seq/rev path as everything else.
func insertSystem(ctx context.Context, tx pgx.Tx, p auth.Principal, convID uuid.UUID, event string, fields map[string]any) (int64, error) {
	body := map[string]any{"v": 1, "type": "system", "event": event, "actor": p.AccountID}
	for k, v := range fields {
		body[k] = v
	}
	payload, _ := json.Marshal(body)
	var seq, rev int64
	if err := tx.QueryRow(ctx, `UPDATE conversations SET next_seq = next_seq + 1, next_rev = next_rev + 1, updated_at = now()
		WHERE id = $1 RETURNING next_seq - 1, next_rev - 1`, convID).Scan(&seq, &rev); err != nil {
		return 0, err
	}
	_, err := tx.Exec(ctx, `INSERT INTO messages (conversation_id, seq, rev, sender_account_id, sender_device_id, client_msg_id, msg_type, envelope, payload, size_bytes)
		VALUES ($1, $2, $3, $4, $5, $6, 'system', 'plain-v0', $7, $8)`,
		convID, seq, rev, p.AccountID, p.DeviceID, uuid.Must(uuid.NewV7()), payload, len(payload))
	return seq, err
}

func (s *Service) resolveUsers(ctx context.Context, p auth.Principal, usernames []string) ([]uuid.UUID, error) {
	seen := map[uuid.UUID]bool{}
	var ids []uuid.UUID
	for _, u := range usernames {
		user, err := s.users.UserByUsername(ctx, strings.TrimPrefix(strings.TrimSpace(u), "@"))
		if err != nil {
			return nil, err
		}
		if user.ID == p.AccountID || seen[user.ID] {
			continue
		}
		seen[user.ID] = true
		ids = append(ids, user.ID)
	}
	return ids, nil
}

// afterGroupChange broadcasts the new system message plus a conversation refresh hint to
// current members and to anyone whose membership just ended.
func (s *Service) afterGroupChange(ctx context.Context, p auth.Principal, convID uuid.UUID, seq int64, alsoNotify ...uuid.UUID) {
	if seq > 0 {
		if msg, err := fetchOne(ctx, s.pool, p.AccountID, convID, seq); err == nil {
			s.broadcastMessage(ctx, "message.new", msg)
		}
	}
	ids, _ := s.memberAccounts(ctx, convID)
	s.notify.Notify(append(ids, alsoNotify...), map[string]any{"type": "conversation.updated", "conversation_id": convID})
}

// CreateGroup creates a group owned by the caller and invites the given usernames.
func (s *Service) CreateGroup(ctx context.Context, p auth.Principal, title string, usernames []string) (Conversation, error) {
	title, err := validTitle(title)
	if err != nil {
		return Conversation{}, err
	}
	if len(usernames) == 0 {
		return Conversation{}, apperr.Invalid("no_members", "Add at least one person")
	}
	if len(usernames) >= maxGroupMembers {
		return Conversation{}, apperr.Invalid("too_many_members", "Groups are limited to 256 people")
	}
	ids, err := s.resolveUsers(ctx, p, usernames)
	if err != nil {
		return Conversation{}, err
	}
	if len(ids) == 0 {
		return Conversation{}, apperr.Invalid("no_members", "Add at least one other person")
	}
	convID := uuid.Must(uuid.NewV7())
	var seq int64
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `INSERT INTO conversations (id, kind, title, created_by) VALUES ($1, 'group', $2, $3)`, convID, title, p.AccountID); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO conversation_members (conversation_id, account_id, role, state) VALUES ($1, $2, 'owner', 'active')`, convID, p.AccountID); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO conversation_members (conversation_id, account_id, role, state, added_by)
			SELECT $1, unnest($2::uuid[]), 'member', 'requested', $3`, convID, ids, p.AccountID); err != nil {
			return err
		}
		seq, err = insertSystem(ctx, tx, p, convID, "group_created", map[string]any{"title": title, "targets": ids})
		return err
	})
	if err != nil {
		return Conversation{}, err
	}
	s.afterGroupChange(ctx, p, convID, seq)
	return s.Get(ctx, p, convID)
}

// GroupUpdate changes a group's name and/or photo. AvatarAttachmentID "" removes the photo.
type GroupUpdate struct {
	Title              *string `json:"title"`
	AvatarAttachmentID *string `json:"avatar_attachment_id"`
}

// UpdateGroup applies a GroupUpdate (admins only).
func (s *Service) UpdateGroup(ctx context.Context, p auth.Principal, convID uuid.UUID, in GroupUpdate) (Conversation, error) {
	if in.Title == nil && in.AvatarAttachmentID == nil {
		return Conversation{}, apperr.Invalid("nothing_to_update", "Nothing to update")
	}
	var lastSeq int64
	var oldAvatar *uuid.UUID
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		mem, err := requireActive(ctx, tx, convID, p.AccountID, true)
		if err != nil {
			return err
		}
		if mem.Kind != "group" {
			return apperr.Invalid("not_a_group", "Only groups have a name and photo")
		}
		if !mem.isAdmin() {
			return apperr.Forbidden("forbidden", "Only group admins can change the group name or photo")
		}
		if in.Title != nil {
			t, err := validTitle(*in.Title)
			if err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `UPDATE conversations SET title = $2 WHERE id = $1`, convID, t); err != nil {
				return err
			}
			if lastSeq, err = insertSystem(ctx, tx, p, convID, "title_changed", map[string]any{"title": t}); err != nil {
				return err
			}
		}
		if in.AvatarAttachmentID != nil {
			if err := tx.QueryRow(ctx, `SELECT avatar_attachment_id FROM conversations WHERE id = $1`, convID).Scan(&oldAvatar); err != nil {
				return err
			}
			var newAvatar *uuid.UUID
			if *in.AvatarAttachmentID != "" {
				id, err := uuid.Parse(*in.AvatarAttachmentID)
				if err != nil {
					return apperr.Invalid("invalid_attachment", "Invalid attachment id")
				}
				var ok bool
				if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM attachments WHERE id = $1 AND conversation_id = $2 AND kind = 'image'
					AND purpose = 'avatar' AND uploader_account_id = $3 AND deleted_at IS NULL)`, id, convID, p.AccountID).Scan(&ok); err != nil {
					return err
				}
				if !ok {
					return apperr.Invalid("invalid_attachment", "Upload the photo to this group first")
				}
				newAvatar = &id
			}
			if _, err := tx.Exec(ctx, `UPDATE conversations SET avatar_attachment_id = $2 WHERE id = $1`, convID, newAvatar); err != nil {
				return err
			}
			if lastSeq, err = insertSystem(ctx, tx, p, convID, "photo_changed", map[string]any{"removed": newAvatar == nil}); err != nil {
				return err
			}
			if oldAvatar != nil && newAvatar != nil && *oldAvatar == *newAvatar {
				oldAvatar = nil
			}
		}
		return nil
	})
	if err != nil {
		return Conversation{}, err
	}
	if oldAvatar != nil {
		s.deleteAttachment(ctx, *oldAvatar)
	}
	s.afterGroupChange(ctx, p, convID, lastSeq)
	return s.Get(ctx, p, convID)
}

// AddMembers invites people to a group (admins only). Already-present people are skipped;
// people who left or were removed are invited again and see history from now on.
func (s *Service) AddMembers(ctx context.Context, p auth.Principal, convID uuid.UUID, usernames []string) (Conversation, error) {
	if len(usernames) == 0 || len(usernames) > maxGroupMembers {
		return Conversation{}, apperr.Invalid("invalid_members", "Provide 1–256 usernames")
	}
	ids, err := s.resolveUsers(ctx, p, usernames)
	if err != nil {
		return Conversation{}, err
	}
	var seq int64
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		mem, err := requireActive(ctx, tx, convID, p.AccountID, true)
		if err != nil {
			return err
		}
		if mem.Kind != "group" {
			return apperr.Invalid("not_a_group", "People can only be added to groups")
		}
		if !mem.isAdmin() {
			return apperr.Forbidden("forbidden", "Only group admins can add people")
		}
		var nextSeq int64
		if err := tx.QueryRow(ctx, `SELECT next_seq FROM conversations WHERE id = $1 FOR UPDATE`, convID).Scan(&nextSeq); err != nil {
			return err
		}
		rows, err := tx.Query(ctx, `INSERT INTO conversation_members (conversation_id, account_id, role, state, joined_seq, added_by)
			SELECT $1, unnest($2::uuid[]), 'member', 'requested', $3, $4
			ON CONFLICT (conversation_id, account_id) DO UPDATE
			  SET state = 'requested', role = 'member', joined_seq = EXCLUDED.joined_seq, added_by = EXCLUDED.added_by,
			      read_seq = 0, joined_at = now(), left_at = NULL
			  WHERE conversation_members.state IN ('left','removed')
			RETURNING account_id`, convID, ids, nextSeq, p.AccountID)
		if err != nil {
			return err
		}
		added, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
		if err != nil {
			return err
		}
		var count int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM conversation_members WHERE conversation_id = $1 AND state IN ('active','requested')`, convID).Scan(&count); err != nil {
			return err
		}
		if count > maxGroupMembers {
			return apperr.Invalid("too_many_members", "Groups are limited to 256 people")
		}
		if len(added) == 0 {
			return nil
		}
		seq, err = insertSystem(ctx, tx, p, convID, "members_added", map[string]any{"targets": added})
		return err
	})
	if err != nil {
		return Conversation{}, err
	}
	s.afterGroupChange(ctx, p, convID, seq)
	return s.Get(ctx, p, convID)
}

// RemoveMember removes someone from a group. Removing yourself is leaving.
func (s *Service) RemoveMember(ctx context.Context, p auth.Principal, convID, target uuid.UUID) error {
	if target == p.AccountID {
		return s.Leave(ctx, p, convID)
	}
	var seq int64
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		mem, err := requireActive(ctx, tx, convID, p.AccountID, true)
		if err != nil {
			return err
		}
		if mem.Kind != "group" {
			return apperr.Invalid("not_a_group", "People can only be removed from groups")
		}
		if !mem.isAdmin() {
			return apperr.Forbidden("forbidden", "Only group admins can remove people")
		}
		var role string
		err = tx.QueryRow(ctx, `SELECT role FROM conversation_members WHERE conversation_id = $1 AND account_id = $2 AND state IN ('active','requested') FOR UPDATE`,
			convID, target).Scan(&role)
		if errors.Is(err, pgx.ErrNoRows) {
			return apperr.NotFound("That person is not in this group")
		}
		if err != nil {
			return err
		}
		if role == "owner" || (role == "admin" && mem.Role != "owner") {
			return apperr.Forbidden("forbidden", "Only the group owner can remove an admin, and the owner cannot be removed")
		}
		if seq, err = insertSystem(ctx, tx, p, convID, "member_removed", map[string]any{"targets": []uuid.UUID{target}}); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `UPDATE conversation_members SET state = 'removed', left_at = now(), role = 'member' WHERE conversation_id = $1 AND account_id = $2`, convID, target)
		return err
	})
	if err != nil {
		return err
	}
	s.afterGroupChange(ctx, p, convID, seq, target)
	return nil
}

// Leave leaves a group (or declines an invitation). An owner who leaves hands ownership to
// the longest-standing admin, else the longest-standing active member.
func (s *Service) Leave(ctx context.Context, p auth.Principal, convID uuid.UUID) error {
	var seq int64
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		mem, err := requireMember(ctx, tx, convID, p.AccountID, true)
		if err != nil {
			return err
		}
		if mem.Kind != "group" {
			return apperr.Invalid("not_a_group", "You can only leave groups")
		}
		event := "member_left"
		if mem.State == "requested" {
			event = "invite_declined"
		}
		if seq, err = insertSystem(ctx, tx, p, convID, event, nil); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE conversation_members SET state = 'left', left_at = now(), role = 'member' WHERE conversation_id = $1 AND account_id = $2`, convID, p.AccountID); err != nil {
			return err
		}
		if mem.Role == "owner" {
			_, err = tx.Exec(ctx, `UPDATE conversation_members SET role = 'owner' WHERE conversation_id = $1 AND account_id = (
				SELECT account_id FROM conversation_members WHERE conversation_id = $1 AND state = 'active'
				ORDER BY (role = 'admin') DESC, joined_at, account_id LIMIT 1)`, convID)
		}
		return err
	})
	if err != nil {
		return err
	}
	s.afterGroupChange(ctx, p, convID, seq, p.AccountID)
	return nil
}

// SetRole promotes a member to admin or demotes an admin (admins promote; only the owner demotes).
func (s *Service) SetRole(ctx context.Context, p auth.Principal, convID, target uuid.UUID, role string) (Conversation, error) {
	if role != "admin" && role != "member" {
		return Conversation{}, apperr.Invalid("invalid_role", "Role must be admin or member")
	}
	var seq int64
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		mem, err := requireActive(ctx, tx, convID, p.AccountID, true)
		if err != nil {
			return err
		}
		if mem.Kind != "group" || !mem.isAdmin() {
			return apperr.Forbidden("forbidden", "Only group admins can change roles")
		}
		var cur, state string
		err = tx.QueryRow(ctx, `SELECT role, state FROM conversation_members WHERE conversation_id = $1 AND account_id = $2 AND state IN ('active','requested') FOR UPDATE`,
			convID, target).Scan(&cur, &state)
		if errors.Is(err, pgx.ErrNoRows) {
			return apperr.NotFound("That person is not in this group")
		}
		if err != nil {
			return err
		}
		switch {
		case cur == role:
			return nil
		case cur == "owner":
			return apperr.Forbidden("forbidden", "The owner's role cannot be changed")
		case cur == "admin" && mem.Role != "owner":
			return apperr.Forbidden("forbidden", "Only the group owner can demote an admin")
		case state != "active":
			return apperr.Invalid("not_active", "Invited people must join before becoming admin")
		}
		if _, err := tx.Exec(ctx, `UPDATE conversation_members SET role = $3 WHERE conversation_id = $1 AND account_id = $2`, convID, target, role); err != nil {
			return err
		}
		seq, err = insertSystem(ctx, tx, p, convID, "role_changed", map[string]any{"targets": []uuid.UUID{target}, "role": role})
		return err
	})
	if err != nil {
		return Conversation{}, err
	}
	s.afterGroupChange(ctx, p, convID, seq)
	return s.Get(ctx, p, convID)
}

// MaxGroupCall is the most people in one group call (mesh WebRTC: every phone sends its
// audio/video to every other phone, so this must stay small).
const MaxGroupCall = 8

// CallPeers returns who to ring: the other member of a 1:1 chat, or the other active
// members of a group (group=true).
func (s *Service) CallPeers(ctx context.Context, convID, account uuid.UUID) ([]uuid.UUID, bool, error) {
	mem, err := requireMember(ctx, s.pool, convID, account, false)
	if err != nil {
		return nil, false, err
	}
	if mem.State != "active" {
		return nil, false, apperr.Forbidden("not_accepted", "Accept this chat before calling")
	}
	group := mem.Kind != "direct"
	if !group {
		if err := s.directPeerBlocked(ctx, convID, account); err != nil {
			return nil, false, err
		}
	}
	if group && mem.Kind != "group" {
		return nil, false, apperr.Invalid("calls_unavailable", "Calls aren't available here")
	}
	rows, err := s.pool.Query(ctx, `SELECT account_id, state FROM conversation_members WHERE conversation_id = $1 AND account_id <> $2`, convID, account)
	if err != nil {
		return nil, false, err
	}
	var peers []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		var st string
		if err := rows.Scan(&id, &st); err != nil {
			rows.Close()
			return nil, false, err
		}
		if st != "active" {
			if !group && st == "requested" {
				rows.Close()
				return nil, false, apperr.Forbidden("not_accepted", "They haven't accepted your message request yet")
			}
			continue // groups: only ring people who are in the group
		}
		peers = append(peers, id)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return nil, false, err
	}
	if len(peers) == 0 {
		return nil, false, apperr.Invalid("nobody_to_call", "There's nobody else in this chat to call")
	}
	return peers, group, nil
}

// RecordCall adds a call entry (missed/declined/completed…) to the conversation history.
func (s *Service) RecordCall(ctx context.Context, p auth.Principal, convID uuid.UUID, fields map[string]any) {
	var seq int64
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		var err error
		seq, err = insertSystem(ctx, tx, p, convID, "call", fields)
		return err
	})
	if err == nil {
		s.afterGroupChange(ctx, p, convID, seq)
	}
}
