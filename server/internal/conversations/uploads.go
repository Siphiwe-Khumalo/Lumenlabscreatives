package conversations

import (
	"context"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
)

// Resumable uploads (ADR-024): a client creates a session with the total size, sends chunks at
// the offset the server reports, and can resume after network loss, app restart or reboot by
// asking for the current offset. Completing the session validates and stores the media exactly
// like a single-request upload. Sessions expire after sessionTTL.

// UploadSession is the client-visible state of a resumable upload.
type UploadSession struct {
	ID            uuid.UUID       `json:"id"`
	SizeBytes     int64           `json:"size_bytes"`
	ReceivedBytes int64           `json:"received_bytes"`
	MaxChunkBytes int             `json:"max_chunk_bytes"`
	ExpiresAt     time.Time       `json:"expires_at"`
	Attachment    *AttachmentInfo `json:"attachment,omitempty"` // set once completed
}

var errSessionNotFound = apperr.NotFound("Upload not found")

func (s *Service) sessionPath(id uuid.UUID) (string, error) {
	dir, err := s.stagingDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, "session-"+id.String()), nil
}

// CreateUploadSession authorises the destination and reserves a staging file.
func (s *Service) CreateUploadSession(ctx context.Context, p auth.Principal, convID *uuid.UUID, in UploadInput, size int64) (UploadSession, error) {
	if err := s.checkUploadTarget(ctx, p, convID, &in); err != nil {
		return UploadSession{}, err
	}
	if size <= 0 {
		return UploadSession{}, apperr.Invalid("invalid_size", "size_bytes must be positive")
	}
	if size > s.MaxUploadFor(in.Kind) {
		return UploadSession{}, apperr.TooLarge("The file is too large")
	}
	var open int
	if err := s.pool.QueryRow(ctx, `SELECT count(*) FROM upload_sessions WHERE account_id = $1 AND attachment_id IS NULL AND expires_at > now()`,
		p.AccountID).Scan(&open); err != nil {
		return UploadSession{}, err
	}
	if open >= 20 {
		return UploadSession{}, apperr.RateLimited()
	}
	us := UploadSession{ID: uuid.Must(uuid.NewV7()), SizeBytes: size, MaxChunkBytes: MaxChunkBytes, ExpiresAt: s.now().Add(sessionTTL)}
	path, err := s.sessionPath(us.ID)
	if err != nil {
		return UploadSession{}, err
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
	if err != nil {
		return UploadSession{}, err
	}
	f.Close()
	var dur *int
	if in.DurationMs > 0 {
		dur = &in.DurationMs
	}
	_, err = s.pool.Exec(ctx, `INSERT INTO upload_sessions (id, account_id, conversation_id, kind, purpose, quality, filename, duration_ms, size_bytes, expires_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
		us.ID, p.AccountID, convID, in.Kind, in.Purpose, in.Quality, nullIfEmpty(in.Filename), dur, size, us.ExpiresAt)
	if err != nil {
		os.Remove(path)
		return UploadSession{}, err
	}
	return us, nil
}

// UploadSessionState returns the session (for resuming: received_bytes is where to continue).
func (s *Service) UploadSessionState(ctx context.Context, p auth.Principal, id uuid.UUID) (UploadSession, error) {
	us := UploadSession{ID: id, MaxChunkBytes: MaxChunkBytes}
	var att *uuid.UUID
	err := s.pool.QueryRow(ctx, `SELECT size_bytes, received_bytes, expires_at, attachment_id FROM upload_sessions
		WHERE id = $1 AND account_id = $2 AND expires_at > now()`, id, p.AccountID).Scan(&us.SizeBytes, &us.ReceivedBytes, &us.ExpiresAt, &att)
	if errors.Is(err, pgx.ErrNoRows) {
		return us, errSessionNotFound
	}
	if err != nil {
		return us, err
	}
	if att != nil {
		infos, err := s.attachmentInfos(ctx, []uuid.UUID{*att}, "")
		if err != nil {
			return us, err
		}
		if a, ok := infos[*att]; ok {
			us.Attachment = &a
		}
	}
	return us, nil
}

// PutUploadChunk appends a chunk at offset. A mismatched offset is a 409 carrying the current
// offset, so a client that lost track (e.g. a response never arrived) can resume correctly.
func (s *Service) PutUploadChunk(ctx context.Context, p auth.Principal, id uuid.UUID, offset int64, body io.Reader) (UploadSession, error) {
	var us UploadSession
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		var att *uuid.UUID
		err := tx.QueryRow(ctx, `SELECT size_bytes, received_bytes, expires_at, attachment_id FROM upload_sessions
			WHERE id = $1 AND account_id = $2 AND expires_at > now() FOR UPDATE`, id, p.AccountID).Scan(&us.SizeBytes, &us.ReceivedBytes, &us.ExpiresAt, &att)
		if errors.Is(err, pgx.ErrNoRows) {
			return errSessionNotFound
		}
		if err != nil {
			return err
		}
		us.ID, us.MaxChunkBytes = id, MaxChunkBytes
		if att != nil {
			return apperr.Conflict("upload_completed", "This upload is already complete")
		}
		if offset != us.ReceivedBytes {
			return &apperr.Error{Status: 409, Code: "offset_mismatch", Detail: "Resume from received_bytes",
				Fields: map[string]string{"received_bytes": strconv.FormatInt(us.ReceivedBytes, 10)}}
		}
		path, err := s.sessionPath(id)
		if err != nil {
			return err
		}
		f, err := os.OpenFile(path, os.O_WRONLY, 0)
		if err != nil {
			return errSessionNotFound
		}
		defer f.Close()
		if _, err := f.Seek(offset, io.SeekStart); err != nil {
			return err
		}
		room := min(int64(MaxChunkBytes), us.SizeBytes-offset)
		n, err := io.Copy(f, io.LimitReader(body, room+1))
		if n > room {
			_ = f.Truncate(offset) // reject the whole chunk
			return apperr.TooLarge("Chunk exceeds the declared size or the chunk limit")
		}
		if err != nil { // partial chunks are discarded so offsets stay exact
			_ = f.Truncate(offset)
			return apperr.BadRequest("Upload was interrupted")
		}
		if err := f.Sync(); err != nil {
			return err
		}
		us.ReceivedBytes = offset + n
		_, err = tx.Exec(ctx, `UPDATE upload_sessions SET received_bytes = $2 WHERE id = $1`, id, us.ReceivedBytes)
		return err
	})
	return us, err
}

// CompleteUploadSession validates and stores the media. Repeating it returns the same attachment.
func (s *Service) CompleteUploadSession(ctx context.Context, p auth.Principal, id uuid.UUID) (AttachmentInfo, error) {
	var in UploadInput
	var convID, att *uuid.UUID
	var size, received int64
	var filename *string
	var dur *int
	err := s.pool.QueryRow(ctx, `SELECT conversation_id, kind, purpose, quality, filename, duration_ms, size_bytes, received_bytes, attachment_id
		FROM upload_sessions WHERE id = $1 AND account_id = $2 AND expires_at > now()`, id, p.AccountID).
		Scan(&convID, &in.Kind, &in.Purpose, &in.Quality, &filename, &dur, &size, &received, &att)
	if errors.Is(err, pgx.ErrNoRows) {
		return AttachmentInfo{}, errSessionNotFound
	}
	if err != nil {
		return AttachmentInfo{}, err
	}
	if att != nil {
		infos, err := s.attachmentInfos(ctx, []uuid.UUID{*att}, "")
		if a, ok := infos[*att]; ok && err == nil {
			return a, nil
		}
		return AttachmentInfo{}, errSessionNotFound
	}
	if received != size {
		return AttachmentInfo{}, apperr.Conflict("upload_incomplete", "Not all bytes have been received")
	}
	if filename != nil {
		in.Filename = *filename
	}
	if dur != nil {
		in.DurationMs = *dur
	}
	path, err := s.sessionPath(id)
	if err != nil {
		return AttachmentInfo{}, err
	}
	// Claim the session so a concurrent complete can't process the same file twice.
	claimed := path + ".processing"
	if err := os.Rename(path, claimed); err != nil {
		return AttachmentInfo{}, apperr.Conflict("upload_in_progress", "This upload is already being processed")
	}
	in.StagedPath = claimed
	info, err := s.Upload(ctx, p, convID, in)
	if err != nil {
		// Validation failures end the session: the bytes were not acceptable.
		_, _ = s.pool.Exec(ctx, `DELETE FROM upload_sessions WHERE id = $1`, id)
		return AttachmentInfo{}, err
	}
	_, err = s.pool.Exec(ctx, `UPDATE upload_sessions SET attachment_id = $2 WHERE id = $1`, id, info.ID)
	return info, err
}

// cleanupSessions removes expired sessions and their staging files.
func (s *Service) cleanupSessions(ctx context.Context) (int, error) {
	rows, err := s.pool.Query(ctx, `DELETE FROM upload_sessions WHERE expires_at < now() RETURNING id`)
	if err != nil {
		return 0, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return 0, err
	}
	for _, id := range ids {
		if p, err := s.sessionPath(id); err == nil {
			os.Remove(p)
			os.Remove(p + ".processing")
		}
	}
	return len(ids), nil
}
