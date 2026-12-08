package identity

import (
	"context"
	"time"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"

	"github.com/jackc/pgx/v5"
)

// Failed-login backoff (per account, stored in Postgres so it survives deploys and applies
// across instances): after maxFailedLogins failures inside failedLoginWindow, further
// attempts are refused until the oldest failure ages out. The per-IP limiter still applies.
const (
	maxFailedLogins   = 10
	failedLoginWindow = 15 * time.Minute
)

func (s *Service) loginLocked(ctx context.Context, accountID uuid.UUID) (bool, error) {
	var n int
	err := s.pool.QueryRow(ctx, `SELECT count(*) FROM security_events
		WHERE account_id = $1 AND kind = 'login_failed' AND at > $2`, accountID, s.now().Add(-failedLoginWindow)).Scan(&n)
	return n >= maxFailedLogins, err
}

// Device is one signed-in device of the caller.
type Device struct {
	ID         uuid.UUID  `json:"id"`
	Platform   string     `json:"platform"`
	CreatedAt  time.Time  `json:"created_at"`
	LastSeenAt *time.Time `json:"last_seen_at"`
	Current    bool       `json:"current"`
}

// Devices lists the caller's active devices (those with a live session), newest first.
func (s *Service) Devices(ctx context.Context, p auth.Principal) ([]Device, error) {
	rows, err := s.pool.Query(ctx, `SELECT d.id, d.platform, d.created_at, d.last_seen_at FROM devices d
		WHERE d.account_id = $1 AND d.status = 'active'
		  AND EXISTS (SELECT 1 FROM sessions s WHERE s.device_id = d.id AND s.revoked_at IS NULL AND s.refresh_expires_at > now())
		ORDER BY d.created_at DESC`, p.AccountID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Device{}
	for rows.Next() {
		var d Device
		if err := rows.Scan(&d.ID, &d.Platform, &d.CreatedAt, &d.LastSeenAt); err != nil {
			return nil, err
		}
		d.Current = d.ID == p.DeviceID
		out = append(out, d)
	}
	return out, rows.Err()
}

// RevokeDevice signs one of the caller's other devices out and stops its push notifications.
// The current device signs out with Logout instead.
func (s *Service) RevokeDevice(ctx context.Context, p auth.Principal, deviceID uuid.UUID) error {
	if deviceID == p.DeviceID {
		return apperr.BadRequest("Use log out to sign out of this device.")
	}
	return db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx, `UPDATE devices SET status = 'revoked', revoked_at = now() WHERE id = $1 AND account_id = $2 AND status = 'active'`, deviceID, p.AccountID)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return apperr.NotFound("No such device.")
		}
		if _, err := tx.Exec(ctx, `UPDATE sessions SET revoked_at = now() WHERE device_id = $1 AND revoked_at IS NULL`, deviceID); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `DELETE FROM push_tokens WHERE device_id = $1`, deviceID); err != nil {
			return err
		}
		s.event(ctx, tx, p.AccountID, "device_revoked", "")
		return nil
	})
}

// RevokeOtherSessions signs every device except the caller's out.
func (s *Service) RevokeOtherSessions(ctx context.Context, p auth.Principal) error {
	return db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if err := revokeSessions(ctx, tx, p.AccountID, p.SessionID); err != nil {
			return err
		}
		s.event(ctx, tx, p.AccountID, "other_sessions_revoked", "")
		return nil
	})
}
