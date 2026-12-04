package conversations

import (
	"context"
	"crypto/sha256"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/blobstore"
	"pingo/server/internal/media"
)

const (
	maxImageBytes   = 15 << 20
	maxVoiceBytes   = 10 << 20
	maxVoiceMs      = 15 * 60 * 1000
	orphanRetention = 24 * time.Hour
)

// UploadInput describes an attachment upload. The client's claimed type is ignored: the
// stored type comes from inspecting the bytes.
type UploadInput struct {
	Kind       string // image | file | voice
	Purpose    string // message | avatar
	Filename   string
	DurationMs int
	Data       []byte
}

// MaxUploadFor returns the byte limit for an attachment kind.
func (s *Service) MaxUploadFor(kind string) int {
	switch kind {
	case "image":
		return min(maxImageBytes, s.maxUploadBytes)
	case "voice":
		return min(maxVoiceBytes, s.maxUploadBytes)
	}
	return s.maxUploadBytes
}

func mediaError(err error) error {
	switch {
	case errors.Is(err, media.ErrUnsupported):
		return &apperr.Error{Status: 415, Code: "unsupported_file_type", Detail: "This file type isn't supported"}
	case errors.Is(err, media.ErrTooLarge):
		return apperr.TooLarge("Image dimensions are too large")
	case errors.Is(err, media.ErrCorrupt):
		return apperr.Invalid("corrupt_file", "The file is damaged or not what its name says")
	}
	return err
}

// Upload validates and stores an attachment for a conversation the caller belongs to.
// It is linked to a message when that message is sent (or set as the group photo).
func (s *Service) Upload(ctx context.Context, p auth.Principal, convID uuid.UUID, in UploadInput) (AttachmentInfo, error) {
	mem, err := requireMember(ctx, s.pool, convID, p.AccountID, false)
	if err != nil {
		return AttachmentInfo{}, err
	}
	switch in.Purpose {
	case "", "message":
		in.Purpose = "message"
	case "avatar":
		if in.Kind != "image" || mem.Kind != "group" || !mem.isAdmin() || mem.State != "active" {
			return AttachmentInfo{}, apperr.Forbidden("forbidden", "Only group admins can set a group photo")
		}
	default:
		return AttachmentInfo{}, apperr.Invalid("invalid_purpose", "Invalid purpose")
	}
	if len(in.Data) == 0 {
		return AttachmentInfo{}, apperr.Invalid("empty_file", "The file is empty")
	}
	if len(in.Data) > s.MaxUploadFor(in.Kind) {
		return AttachmentInfo{}, apperr.TooLarge("The file is too large")
	}

	info := AttachmentInfo{ID: uuid.Must(uuid.NewV7()), Kind: in.Kind}
	var stored, preview []byte
	var filename *string
	var duration *int
	switch in.Kind {
	case "image":
		img, err := media.ProcessImage(in.Data)
		if err != nil {
			return AttachmentInfo{}, mediaError(err)
		}
		stored, preview, info.Mime = img.Data, img.Preview, img.Mime
		info.Width, info.Height = &img.Width, &img.Height
	case "file":
		doc, err := media.CheckDocument(in.Data, in.Filename)
		if err != nil {
			return AttachmentInfo{}, mediaError(err)
		}
		stored, info.Mime, info.Filename = in.Data, doc.Mime, doc.Filename
		filename = &doc.Filename
	case "voice":
		au, err := media.CheckAudio(in.Data)
		if err != nil {
			return AttachmentInfo{}, mediaError(err)
		}
		if in.DurationMs <= 0 || in.DurationMs > maxVoiceMs {
			return AttachmentInfo{}, apperr.Invalid("invalid_duration", "Voice notes must be between 1 second and 15 minutes")
		}
		stored, info.Mime = in.Data, au.Mime
		duration = &in.DurationMs
		info.DurationMs = duration
	default:
		return AttachmentInfo{}, apperr.Invalid("invalid_kind", "kind must be image, file or voice")
	}
	info.SizeBytes = int64(len(stored))
	sum := sha256.Sum256(stored)

	key := blobstore.NewKey()
	if err := s.blobs.Put(key, stored); err != nil {
		return AttachmentInfo{}, err
	}
	var previewKey *string
	if preview != nil {
		pk := key + ".preview"
		if err := s.blobs.Put(pk, preview); err != nil {
			_ = s.blobs.Delete(key)
			return AttachmentInfo{}, err
		}
		previewKey = &pk
		info.HasPreview = true
	}
	_, err = s.pool.Exec(ctx, `INSERT INTO attachments (id, conversation_id, uploader_account_id, kind, purpose, mime, filename, size_bytes, sha256,
		width, height, duration_ms, storage_key, preview_key) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)`,
		info.ID, convID, p.AccountID, info.Kind, in.Purpose, info.Mime, filename, info.SizeBytes, sum[:],
		info.Width, info.Height, duration, key, previewKey)
	if err != nil {
		_ = s.blobs.Delete(key)
		if previewKey != nil {
			_ = s.blobs.Delete(*previewKey)
		}
		return AttachmentInfo{}, err
	}
	return info, nil
}

// Download is an authorised attachment read.
type Download struct {
	Mime, Filename, Kind string
	CreatedAt            time.Time
	Body                 blobstore.ReadSeekCloser
}

var errAttachmentNotFound = apperr.NotFound("Attachment not found")

// OpenAttachment authorises and opens an attachment (or its preview). Access rules:
// the caller is a current member of the attachment's conversation, and the message carrying
// it is visible to them (sent at or after they joined). Unsent uploads are visible only to
// the uploader; group photos to every member. Everything else is 404.
func (s *Service) OpenAttachment(ctx context.Context, p auth.Principal, id uuid.UUID, preview bool) (Download, error) {
	var convID uuid.UUID
	var uploader *uuid.UUID
	var purpose, mime, kind, storageKey string
	var filename, previewKey *string
	var msgSeq *int64
	var deleted bool
	var d Download
	err := s.pool.QueryRow(ctx, `SELECT conversation_id, uploader_account_id, purpose, mime, kind, filename, storage_key, preview_key,
		message_seq, deleted_at IS NOT NULL, created_at FROM attachments WHERE id = $1`, id).
		Scan(&convID, &uploader, &purpose, &mime, &kind, &filename, &storageKey, &previewKey, &msgSeq, &deleted, &d.CreatedAt)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && deleted) {
		return d, errAttachmentNotFound
	}
	if err != nil {
		return d, err
	}
	mem, err := requireMember(ctx, s.pool, convID, p.AccountID, false)
	if err != nil {
		return d, errAttachmentNotFound
	}
	isUploader := uploader != nil && *uploader == p.AccountID
	switch {
	case purpose == "avatar":
	case msgSeq == nil && !isUploader:
		return d, errAttachmentNotFound
	case msgSeq != nil && *msgSeq < mem.JoinedSeq:
		return d, errAttachmentNotFound
	}
	key := storageKey
	d.Mime, d.Kind = mime, kind
	if filename != nil {
		d.Filename = *filename
	}
	if preview {
		if previewKey == nil {
			return d, errAttachmentNotFound
		}
		key, d.Mime = *previewKey, "image/jpeg"
	}
	d.Body, err = s.blobs.Open(key)
	if errors.Is(err, blobstore.ErrNotFound) {
		return d, errAttachmentNotFound
	}
	return d, err
}

// deleteAttachment marks an attachment deleted and erases its bytes.
func (s *Service) deleteAttachment(ctx context.Context, id uuid.UUID) {
	var key string
	var preview *string
	if err := s.pool.QueryRow(ctx, `UPDATE attachments SET deleted_at = now() WHERE id = $1 AND deleted_at IS NULL RETURNING storage_key, preview_key`, id).
		Scan(&key, &preview); err != nil {
		return
	}
	_ = s.blobs.Delete(key)
	if preview != nil {
		_ = s.blobs.Delete(*preview)
	}
}

// CleanupOrphans erases uploads that were never sent within orphanRetention (abandoned
// composer drafts, failed sends) and avatars that are no longer in use.
func (s *Service) CleanupOrphans(ctx context.Context) (int, error) {
	rows, err := s.pool.Query(ctx, `SELECT a.id FROM attachments a WHERE a.deleted_at IS NULL AND a.created_at < $1 AND (
		(a.purpose = 'message' AND a.message_seq IS NULL) OR
		(a.purpose = 'avatar' AND NOT EXISTS (SELECT 1 FROM conversations c WHERE c.avatar_attachment_id = a.id)))
		LIMIT 1000`, s.now().Add(-orphanRetention))
	if err != nil {
		return 0, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return 0, err
	}
	for _, id := range ids {
		s.deleteAttachment(ctx, id)
	}
	return len(ids), nil
}
