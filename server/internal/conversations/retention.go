package conversations

import (
	"context"
	"log/slog"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// Retention keeps chat media on the server only as long as needed (WhatsApp-style): once every
// member who can see the message has downloaded it, it is erased after Grace; undownloaded media
// is erased after Max regardless. Devices keep their own saved copies. Zero Grace disables it.
type Retention struct {
	Grace time.Duration // e.g. 48h after everyone has it
	Max   time.Duration // e.g. 30 days at most
}

// SetRetention enables media retention.
func (s *Service) SetRetention(r Retention) { s.retention = r }

// recordDownload notes that a member has fetched the full media (previews don't count).
func (s *Service) recordDownload(ctx context.Context, attachmentID, account uuid.UUID) {
	_, _ = s.pool.Exec(ctx, `INSERT INTO attachment_downloads (attachment_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, attachmentID, account)
}

// PurgeDeliveredMedia erases chat media whose retention has passed. Messages remain; their
// attachment is marked expired so apps show "no longer available" where it wasn't saved.
func (s *Service) PurgeDeliveredMedia(ctx context.Context) (int, error) {
	if s.retention.Grace <= 0 {
		return 0, nil
	}
	maxAge := s.retention.Max
	if maxAge < s.retention.Grace {
		maxAge = s.retention.Grace
	}
	rows, err := s.pool.Query(ctx, `SELECT a.id FROM attachments a
		WHERE a.purpose = 'message' AND a.deleted_at IS NULL AND a.message_seq IS NOT NULL
		  AND a.created_at < $1
		  AND (a.created_at < $2 OR NOT EXISTS (
		        SELECT 1 FROM conversation_members cm
		        WHERE cm.conversation_id = a.conversation_id AND cm.state = 'active'
		          AND cm.account_id IS DISTINCT FROM a.uploader_account_id AND cm.joined_seq <= a.message_seq
		          AND NOT EXISTS (SELECT 1 FROM attachment_downloads d WHERE d.attachment_id = a.id AND d.account_id = cm.account_id)))
		LIMIT 500`, s.now().Add(-s.retention.Grace), s.now().Add(-maxAge))
	if err != nil {
		return 0, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return 0, err
	}
	for _, id := range ids {
		var key string
		var preview, original, low *string
		if err := s.pool.QueryRow(ctx, `UPDATE attachments SET deleted_at = now(), expired_at = now() WHERE id = $1 AND deleted_at IS NULL
			RETURNING storage_key, preview_key, original_key, low_key`, id).Scan(&key, &preview, &original, &low); err != nil {
			continue
		}
		_ = s.blobs.Delete(key)
		for _, k := range []*string{preview, original, low} {
			if k != nil {
				_ = s.blobs.Delete(*k)
			}
		}
		_, _ = s.pool.Exec(ctx, `DELETE FROM attachment_downloads WHERE attachment_id = $1`, id)
	}
	if len(ids) > 0 {
		slog.Info("media retention: erased delivered media", "count", len(ids))
	}
	return len(ids), nil
}
