package conversations

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// Channels (Phase 4C) are conversations of kind "channel" whose membership is managed by the
// communities module, inside the caller's transaction.

// ChannelRole maps a community role to the conversation role that grants message moderation
// and announcement posting.
func ChannelRole(communityRole string) string {
	switch communityRole {
	case "owner":
		return "owner"
	case "admin", "moderator":
		return "admin"
	}
	return "member"
}

// CreateChannel creates a channel conversation with the given active members (account → community role).
func (s *Service) CreateChannel(ctx context.Context, tx pgx.Tx, title, postPolicy string, creator uuid.UUID, members map[uuid.UUID]string) (uuid.UUID, error) {
	id := uuid.Must(uuid.NewV7())
	if _, err := tx.Exec(ctx, `INSERT INTO conversations (id, kind, title, post_policy, created_by) VALUES ($1, 'channel', $2, $3, $4)`,
		id, title, postPolicy, creator); err != nil {
		return id, err
	}
	for acc, role := range members {
		if err := s.SetChannelMember(ctx, tx, []uuid.UUID{id}, acc, role, true); err != nil {
			return id, err
		}
	}
	return id, nil
}

// SetChannelMember adds (active=true, with the role mapped from the community role) or removes a
// member from channel conversations. New members see the channel's full history.
func (s *Service) SetChannelMember(ctx context.Context, tx pgx.Tx, convIDs []uuid.UUID, accountID uuid.UUID, communityRole string, active bool) error {
	if len(convIDs) == 0 {
		return nil
	}
	if !active {
		_, err := tx.Exec(ctx, `UPDATE conversation_members SET state = 'removed', left_at = now(), role = 'member'
			WHERE conversation_id = ANY($1) AND account_id = $2`, convIDs, accountID)
		return err
	}
	_, err := tx.Exec(ctx, `INSERT INTO conversation_members (conversation_id, account_id, role, state, joined_seq)
		SELECT unnest($1::uuid[]), $2, $3, 'active', 1
		ON CONFLICT (conversation_id, account_id) DO UPDATE SET role = EXCLUDED.role, state = 'active', joined_seq = 1, left_at = NULL`,
		convIDs, accountID, ChannelRole(communityRole))
	return err
}

// ChannelsChanged tells the affected accounts to refresh these channels.
func (s *Service) ChannelsChanged(convIDs, accountIDs []uuid.UUID) {
	for _, id := range convIDs {
		s.notify.Notify(accountIDs, map[string]any{"type": "conversation.updated", "conversation_id": id})
	}
}

// RenameChannel sets a channel's display title.
func (s *Service) RenameChannel(ctx context.Context, tx pgx.Tx, convID uuid.UUID, title string) error {
	_, err := tx.Exec(ctx, `UPDATE conversations SET title = $2 WHERE id = $1 AND kind = 'channel'`, convID, title)
	return err
}
