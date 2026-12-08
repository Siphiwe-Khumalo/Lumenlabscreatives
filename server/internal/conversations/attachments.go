package conversations

import (
	"context"
	"crypto/sha256"
	"errors"
	"io"
	"log/slog"
	"os"
	"path/filepath"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/blobstore"
	"pingo/server/internal/media"
	"pingo/server/internal/transcode"
)

const (
	maxImageBytes   = 50 << 20  // original-quality photos from 50 MP cameras
	maxVoiceBytes   = 10 << 20  //
	maxVideoBytes   = 512 << 20 // ~4 min of 4K or ~8 min of 1080p HD (ADR-024)
	maxVoiceMs      = 15 * 60 * 1000
	maxVideoMs      = 30 * 60 * 1000
	orphanRetention = 24 * time.Hour
	sessionTTL      = 24 * time.Hour
	// SingleRequestMax is the largest upload accepted in one request; larger files must use
	// resumable upload sessions.
	SingleRequestMax = 64 << 20
	// MaxChunkBytes bounds one PUT to an upload session.
	MaxChunkBytes = 8 << 20
)

// StatusAccess decides whether a viewer may download a status attachment (implemented by the
// stories module, which owns statuses and their audiences).
type StatusAccess interface {
	CanViewStatusAttachment(ctx context.Context, viewer, attachmentID uuid.UUID) (bool, error)
}

// CommunityAccess decides who may see community images (communities module).
type CommunityAccess interface {
	CanViewCommunityImage(ctx context.Context, viewer, attachmentID uuid.UUID) (bool, error)
}

// ProfileAccess decides who may see profile photos (identity module).
type ProfileAccess interface {
	CanViewProfilePhoto(ctx context.Context, viewer, attachmentID uuid.UUID) (bool, error)
}

// SetProfileAccess wires the identity module in.
func (s *Service) SetProfileAccess(a ProfileAccess) { s.profileAccess = a }

// SetCommunityAccess wires the communities module in.
func (s *Service) SetCommunityAccess(a CommunityAccess) { s.communityAccess = a }

// SetStatusAccess wires the stories module in (avoids an import cycle).
func (s *Service) SetStatusAccess(a StatusAccess) { s.statusAccess = a }

// EnableTranscoding enables video posters and low renditions (nil disables).
func (s *Service) EnableTranscoding(f *transcode.FFmpeg) { s.ffmpeg = f }

// WaitBackground waits for background media work (used by tests and graceful shutdown).
func (s *Service) WaitBackground() { s.bg.Wait() }

// UploadInput describes an attachment upload. The client's claimed type is ignored: the
// stored type comes from inspecting the bytes.
type UploadInput struct {
	Kind       string // image | file | voice | video
	Purpose    string // message | avatar | status
	Quality    string // hd (default) | original
	Filename   string
	DurationMs int
	// StagedPath is a private local file holding the complete upload; Upload consumes it.
	StagedPath string
}

// MaxUploadFor returns the byte limit for an attachment kind.
func (s *Service) MaxUploadFor(kind string) int64 {
	switch kind {
	case "image":
		return maxImageBytes
	case "voice":
		return maxVoiceBytes
	case "video":
		return maxVideoBytes
	}
	return int64(s.maxUploadBytes)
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

// checkUploadTarget authorises an upload's destination before any bytes are accepted.
func (s *Service) checkUploadTarget(ctx context.Context, p auth.Principal, convID *uuid.UUID, in *UploadInput) error {
	switch in.Quality {
	case "", "hd":
		in.Quality = "hd"
	case "original":
		if in.Kind != "image" && in.Kind != "video" {
			in.Quality = "hd" // documents and voice notes are always kept as sent
		}
	default:
		return apperr.Invalid("invalid_quality", "quality must be hd or original")
	}
	switch in.Kind {
	case "image", "file", "voice", "video":
	default:
		return apperr.Invalid("invalid_kind", "kind must be image, video, file or voice")
	}
	switch in.Purpose {
	case "", "message":
		in.Purpose = "message"
	case "avatar", "status", "community", "profile", "studio":
	default:
		return apperr.Invalid("invalid_purpose", "Invalid purpose")
	}
	if in.Purpose == "studio" {
		if convID != nil || (in.Kind != "image" && in.Kind != "video") {
			return apperr.Invalid("invalid_purpose", "Studio media are photos, GIFs or videos without a conversation")
		}
		return nil
	}
	if in.Purpose == "profile" {
		if convID != nil || in.Kind != "image" {
			return apperr.Invalid("invalid_purpose", "Profile photos are images without a conversation")
		}
		return nil
	}
	if in.Purpose == "community" {
		if convID != nil || in.Kind != "image" {
			return apperr.Invalid("invalid_purpose", "Community images are photos without a conversation")
		}
		return nil
	}
	if in.Purpose == "status" {
		if convID != nil {
			return apperr.Invalid("invalid_purpose", "Status media does not belong to a conversation")
		}
		if in.Kind != "image" && in.Kind != "video" {
			return apperr.Invalid("invalid_kind", "Statuses can contain photos or videos")
		}
		return nil
	}
	if convID == nil {
		return apperr.Invalid("conversation_required", "conversation_id is required")
	}
	mem, err := requireMember(ctx, s.pool, *convID, p.AccountID, false)
	if err != nil {
		return err
	}
	if in.Purpose == "avatar" && (in.Kind != "image" || mem.Kind != "group" || !mem.isAdmin() || mem.State != "active") {
		return apperr.Forbidden("forbidden", "Only group admins can set a group photo")
	}
	return nil
}

// Upload validates a staged upload and stores its variants. convID is nil for status media.
// The attachment is linked when a message or status uses it.
func (s *Service) Upload(ctx context.Context, p auth.Principal, convID *uuid.UUID, in UploadInput) (AttachmentInfo, error) {
	defer os.Remove(in.StagedPath) // consumed or discarded
	if err := s.checkUploadTarget(ctx, p, convID, &in); err != nil {
		return AttachmentInfo{}, err
	}
	st, err := os.Stat(in.StagedPath)
	if err != nil {
		return AttachmentInfo{}, err
	}
	if st.Size() == 0 {
		return AttachmentInfo{}, apperr.Invalid("empty_file", "The file is empty")
	}
	if st.Size() > s.MaxUploadFor(in.Kind) {
		return AttachmentInfo{}, apperr.TooLarge("The file is too large")
	}

	info := AttachmentInfo{ID: uuid.Must(uuid.NewV7()), Kind: in.Kind, Quality: in.Quality}
	key := blobstore.NewKey()
	var put []string // keys written, removed again on failure
	cleanup := func() {
		for _, k := range put {
			_ = s.blobs.Delete(k)
		}
	}
	putBytes := func(k string, b []byte) error {
		if err := s.blobs.Put(k, b); err != nil {
			return err
		}
		put = append(put, k)
		return nil
	}
	var previewKey, originalKey, originalMime, codec *string
	var originalSize *int64
	var filename *string
	var duration *int
	var sum [32]byte

	switch in.Kind {
	case "image":
		data, err := os.ReadFile(in.StagedPath)
		if err != nil {
			return AttachmentInfo{}, err
		}
		img, err := media.ProcessImageQuality(data, in.Quality == "original")
		if err != nil {
			return AttachmentInfo{}, mediaError(err)
		}
		if err := putBytes(key, img.Data); err != nil {
			cleanup()
			return AttachmentInfo{}, err
		}
		pk := key + ".preview"
		if err := putBytes(pk, img.Preview); err != nil {
			cleanup()
			return AttachmentInfo{}, err
		}
		previewKey = &pk
		if img.Original != nil {
			ok, om := key+".orig", img.OriginalMime
			if err := putBytes(ok, img.Original); err != nil {
				cleanup()
				return AttachmentInfo{}, err
			}
			n := int64(len(img.Original))
			originalKey, originalMime, originalSize = &ok, &om, &n
		}
		info.Mime, info.SizeBytes = img.Mime, int64(len(img.Data))
		info.Width, info.Height = &img.Width, &img.Height
		sum = sha256.Sum256(img.Data)
	case "video":
		f, err := os.OpenFile(in.StagedPath, os.O_RDWR, 0)
		if err != nil {
			return AttachmentInfo{}, err
		}
		v, err := media.CheckVideo(f, st.Size())
		if err == nil {
			_, _ = f.Seek(0, io.SeekStart)
			h := sha256.New()
			_, err = io.Copy(h, f)
			copy(sum[:], h.Sum(nil))
		}
		f.Close()
		if err != nil {
			return AttachmentInfo{}, mediaError(err)
		}
		ms := v.DurationMs
		if ms == 0 { // WebM: duration reported by the recorder, range-checked
			ms = in.DurationMs
		}
		if ms <= 0 || ms > maxVideoMs {
			return AttachmentInfo{}, apperr.Invalid("invalid_duration", "Videos must be between 0 and 30 minutes long")
		}
		duration = &ms
		if v.Width > 0 && v.Height > 0 {
			info.Width, info.Height = &v.Width, &v.Height
		}
		if v.Codec != "" {
			codec = &v.Codec
		}
		if s.ffmpeg.Available() {
			if poster, err := s.ffmpeg.Poster(ctx, in.StagedPath, v.Mime); err == nil {
				pk := key + ".preview"
				if err := putBytes(pk, poster); err != nil {
					cleanup()
					return AttachmentInfo{}, err
				}
				previewKey = &pk
			} else {
				slog.Warn("video poster failed", "attachment", info.ID, "err", err)
			}
		}
		// The original is the delivery copy for video: frames untouched, metadata neutralised.
		if err := s.blobs.PutFile(key, in.StagedPath); err != nil {
			cleanup()
			return AttachmentInfo{}, err
		}
		put = append(put, key)
		info.Mime, info.SizeBytes, info.DurationMs = v.Mime, st.Size(), duration
	case "file", "voice":
		data, err := os.ReadFile(in.StagedPath)
		if err != nil {
			return AttachmentInfo{}, err
		}
		if in.Kind == "file" {
			doc, err := media.CheckDocument(data, in.Filename)
			if err != nil {
				return AttachmentInfo{}, mediaError(err)
			}
			info.Mime, info.Filename = doc.Mime, doc.Filename
			filename = &doc.Filename
		} else {
			au, err := media.CheckAudio(data)
			if err != nil {
				return AttachmentInfo{}, mediaError(err)
			}
			if in.DurationMs <= 0 || in.DurationMs > maxVoiceMs {
				return AttachmentInfo{}, apperr.Invalid("invalid_duration", "Voice notes must be between 1 second and 15 minutes")
			}
			info.Mime = au.Mime
			duration = &in.DurationMs
			info.DurationMs = duration
		}
		if err := putBytes(key, data); err != nil {
			cleanup()
			return AttachmentInfo{}, err
		}
		info.SizeBytes = int64(len(data))
		sum = sha256.Sum256(data)
	}
	info.HasPreview = previewKey != nil
	q, om := in.Quality, originalMime
	fillQuality(&info, &q, om, coalesce(originalSize, info.SizeBytes), false, codec)

	_, err = s.pool.Exec(ctx, `INSERT INTO attachments (id, conversation_id, uploader_account_id, kind, purpose, mime, filename, size_bytes, sha256,
		width, height, duration_ms, storage_key, preview_key, quality, original_key, original_mime, original_size, codec)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19)`,
		info.ID, convID, p.AccountID, info.Kind, in.Purpose, info.Mime, filename, info.SizeBytes, sum[:],
		info.Width, info.Height, duration, key, previewKey, in.Quality, originalKey, originalMime, originalSize, codec)
	if err != nil {
		cleanup()
		return AttachmentInfo{}, err
	}
	if in.Kind == "video" && s.ffmpeg.Available() {
		s.bg.Add(1)
		go func() {
			defer s.bg.Done()
			s.makeLowRendition(info.ID, key, info.Mime)
		}()
	}
	return info, nil
}

func coalesce(p *int64, v int64) *int64 {
	if p != nil {
		return p
	}
	return &v
}

// makeLowRendition creates the ≤ 480p H.264 copy in the background. Failures only mean the
// client plays the original.
func (s *Service) makeLowRendition(id uuid.UUID, key, mime string) {
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Minute)
	defer cancel()
	dir, err := s.stagingDir()
	if err != nil {
		return
	}
	src, err := os.CreateTemp(dir, "low-src-*")
	if err != nil {
		return
	}
	defer os.Remove(src.Name())
	rc, err := s.blobs.Open(key)
	if err == nil {
		_, err = io.Copy(src, rc)
		rc.Close()
	}
	src.Close()
	if err != nil {
		return
	}
	out := src.Name() + ".mp4"
	defer os.Remove(out)
	if err := s.ffmpeg.LowRendition(ctx, src.Name(), mime, out); err != nil {
		slog.Warn("low rendition failed", "attachment", id, "err", err)
		return
	}
	st, err := os.Stat(out)
	if err != nil || st.Size() == 0 {
		return
	}
	lowKey := key + ".low"
	if err := s.blobs.PutFile(lowKey, out); err != nil {
		return
	}
	tag, err := s.pool.Exec(ctx, `UPDATE attachments SET low_key = $2, low_size = $3 WHERE id = $1 AND deleted_at IS NULL`, id, lowKey, st.Size())
	if err != nil || tag.RowsAffected() == 0 {
		_ = s.blobs.Delete(lowKey) // deleted meanwhile
	}
}

type stager interface{ StagingDir() (string, error) }

func (s *Service) stagingDir() (string, error) {
	if st, ok := s.blobs.(stager); ok {
		return st.StagingDir()
	}
	d := filepath.Join(os.TempDir(), "pingo-staging")
	return d, os.MkdirAll(d, 0o700)
}

// StageFrom copies at most limit bytes from r into a new private staging file.
func (s *Service) StageFrom(r io.Reader, limit int64) (string, error) {
	dir, err := s.stagingDir()
	if err != nil {
		return "", err
	}
	f, err := os.CreateTemp(dir, "up-*")
	if err != nil {
		return "", err
	}
	n, err := io.Copy(f, io.LimitReader(r, limit+1))
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		os.Remove(f.Name())
		return "", apperr.BadRequest("Upload was interrupted")
	}
	if n > limit {
		os.Remove(f.Name())
		return "", apperr.TooLarge("The file is too large")
	}
	return f.Name(), nil
}

// Download is an authorised attachment read.
type Download struct {
	Mime, Filename, Kind string
	CreatedAt            time.Time
	Body                 blobstore.ReadSeekCloser
}

var errAttachmentNotFound = apperr.NotFound("Attachment not found")

// Variant selects which stored copy of an attachment to read.
type Variant string

const (
	VariantDelivery Variant = ""         // HD delivery copy (or the file itself)
	VariantPreview  Variant = "preview"  // JPEG preview / video poster
	VariantOriginal Variant = "original" // sender's original (quality=original only)
	VariantLow      Variant = "low"      // ≤ 480p rendition (video)
)

// OpenAttachment authorises and opens an attachment variant. Access rules: the caller is a
// current member of the attachment's conversation and the message carrying it is visible to
// them (sent at or after they joined). Unsent uploads are visible only to the uploader; group
// photos to every member; status media to the status audience (StatusAccess). Else 404.
func (s *Service) OpenAttachment(ctx context.Context, p auth.Principal, id uuid.UUID, v Variant) (Download, error) {
	var convID, uploader *uuid.UUID
	var purpose, mime, kind, storageKey, quality string
	var filename, previewKey, originalKey, originalMime, lowKey *string
	var msgSeq *int64
	var statusID *uuid.UUID
	var deleted bool
	var d Download
	err := s.pool.QueryRow(ctx, `SELECT conversation_id, uploader_account_id, purpose, mime, kind, filename, storage_key, preview_key,
		message_seq, deleted_at IS NOT NULL, created_at, quality, original_key, original_mime, low_key, status_id FROM attachments WHERE id = $1`, id).
		Scan(&convID, &uploader, &purpose, &mime, &kind, &filename, &storageKey, &previewKey, &msgSeq, &deleted, &d.CreatedAt,
			&quality, &originalKey, &originalMime, &lowKey, &statusID)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && deleted) {
		return d, errAttachmentNotFound
	}
	if err != nil {
		return d, err
	}
	isUploader := uploader != nil && *uploader == p.AccountID
	if purpose == "status" {
		if !isUploader {
			if s.statusAccess == nil || statusID == nil {
				return d, errAttachmentNotFound
			}
			ok, err := s.statusAccess.CanViewStatusAttachment(ctx, p.AccountID, id)
			if err != nil {
				return d, err
			}
			if !ok {
				return d, errAttachmentNotFound
			}
		}
	} else if purpose == "studio" {
		if !isUploader {
			ok := false
			if s.studioAccess != nil {
				if ok, err = s.studioAccess.CanViewStudioAsset(ctx, p.AccountID, id); err != nil {
					return d, err
				}
			}
			if !ok {
				return d, errAttachmentNotFound
			}
		}
	} else if purpose == "profile" {
		if !isUploader {
			ok := false
			if s.profileAccess != nil {
				if ok, err = s.profileAccess.CanViewProfilePhoto(ctx, p.AccountID, id); err != nil {
					return d, err
				}
			}
			if !ok {
				return d, errAttachmentNotFound
			}
		}
	} else if purpose == "community" {
		if !isUploader {
			ok := false
			if s.communityAccess != nil {
				if ok, err = s.communityAccess.CanViewCommunityImage(ctx, p.AccountID, id); err != nil {
					return d, err
				}
			}
			if !ok {
				return d, errAttachmentNotFound
			}
		}
	} else {
		mem, err := requireMember(ctx, s.pool, *convID, p.AccountID, false)
		if err != nil {
			return d, errAttachmentNotFound
		}
		switch {
		case purpose == "avatar":
		case msgSeq == nil && !isUploader:
			return d, errAttachmentNotFound
		case msgSeq != nil && *msgSeq < mem.JoinedSeq:
			return d, errAttachmentNotFound
		}
	}
	if purpose == "message" {
		if vo, ok := s.viewOnceMediaAllowed(ctx, p.AccountID, id); vo && !ok {
			return d, errAttachmentNotFound // view-once: only right after opening, never the sender
		}
	}
	if purpose == "message" && v != VariantPreview && !isUploader {
		s.recordDownload(ctx, id, p.AccountID)
	}
	key := storageKey
	d.Mime, d.Kind = mime, kind
	if filename != nil {
		d.Filename = *filename
	}
	switch v {
	case VariantPreview:
		if previewKey == nil {
			return d, errAttachmentNotFound
		}
		key, d.Mime = *previewKey, "image/jpeg"
	case VariantOriginal:
		if quality != "original" {
			return d, errAttachmentNotFound
		}
		if originalKey != nil {
			key, d.Mime = *originalKey, *originalMime
		}
	case VariantLow:
		if lowKey == nil {
			return d, errAttachmentNotFound
		}
		key, d.Mime = *lowKey, "video/mp4"
	}
	d.Body, err = s.blobs.Open(key)
	if errors.Is(err, blobstore.ErrNotFound) {
		return d, errAttachmentNotFound
	}
	return d, err
}

// deleteAttachment marks an attachment deleted and erases every stored variant.
func (s *Service) deleteAttachment(ctx context.Context, id uuid.UUID) {
	var key string
	var preview, original, low *string
	if err := s.pool.QueryRow(ctx, `UPDATE attachments SET deleted_at = now() WHERE id = $1 AND deleted_at IS NULL
		RETURNING storage_key, preview_key, original_key, low_key`, id).Scan(&key, &preview, &original, &low); err != nil {
		return
	}
	_ = s.blobs.Delete(key)
	for _, k := range []*string{preview, original, low} {
		if k != nil {
			_ = s.blobs.Delete(*k)
		}
	}
}

// ClaimStatusAttachment links an unused status upload of the caller to a status and returns its
// kind. Called by the stories module when posting.
func (s *Service) ClaimStatusAttachment(ctx context.Context, accountID, attachmentID, statusID uuid.UUID) (AttachmentInfo, error) {
	var info AttachmentInfo
	var quality, origMime, codec *string
	var origSize *int64
	err := s.pool.QueryRow(ctx, `UPDATE attachments SET status_id = $3
		WHERE id = $1 AND uploader_account_id = $2 AND purpose = 'status' AND deleted_at IS NULL AND (status_id IS NULL OR status_id = $3)
		RETURNING id, kind, mime, size_bytes, width, height, duration_ms, preview_key IS NOT NULL, quality, original_mime,
		COALESCE(original_size, size_bytes), codec`,
		attachmentID, accountID, statusID).Scan(&info.ID, &info.Kind, &info.Mime, &info.SizeBytes, &info.Width, &info.Height,
		&info.DurationMs, &info.HasPreview, &quality, &origMime, &origSize, &codec)
	if errors.Is(err, pgx.ErrNoRows) {
		return info, apperr.Invalid("invalid_attachment", "Attachment not found or already used")
	}
	fillQuality(&info, quality, origMime, origSize, false, codec)
	return info, err
}

// StatusAttachmentInfo reads status media metadata (for building status responses).
func (s *Service) StatusAttachmentInfo(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]AttachmentInfo, error) {
	return s.attachmentInfos(ctx, ids, "AND purpose = 'status'")
}

func (s *Service) attachmentInfos(ctx context.Context, ids []uuid.UUID, filter string) (map[uuid.UUID]AttachmentInfo, error) {
	out := map[uuid.UUID]AttachmentInfo{}
	if len(ids) == 0 {
		return out, nil
	}
	rows, err := s.pool.Query(ctx, `SELECT id, kind, mime, size_bytes, width, height, duration_ms, preview_key IS NOT NULL, quality,
		original_mime, COALESCE(original_size, size_bytes), low_key IS NOT NULL, codec, filename
		FROM attachments WHERE id = ANY($1) AND deleted_at IS NULL `+filter, ids)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var a AttachmentInfo
		var quality, origMime, codec *string
		var origSize *int64
		var low bool
		var filename *string
		if err := rows.Scan(&a.ID, &a.Kind, &a.Mime, &a.SizeBytes, &a.Width, &a.Height, &a.DurationMs, &a.HasPreview, &quality,
			&origMime, &origSize, &low, &codec, &filename); err != nil {
			return nil, err
		}
		if filename != nil {
			a.Filename = *filename
		}
		fillQuality(&a, quality, origMime, origSize, low, codec)
		out[a.ID] = a
	}
	return out, rows.Err()
}

// DeleteStatusAttachment erases status media (status deleted or expired).
func (s *Service) DeleteStatusAttachment(ctx context.Context, id uuid.UUID) {
	s.deleteAttachment(ctx, id)
}

// CleanupOrphans erases uploads that were never sent within orphanRetention (abandoned
// composer drafts, failed sends), avatars no longer in use, and expired upload sessions.
func (s *Service) CleanupOrphans(ctx context.Context) (int, error) {
	rows, err := s.pool.Query(ctx, `SELECT a.id FROM attachments a WHERE a.deleted_at IS NULL AND a.created_at < $1 AND (
		(a.purpose = 'message' AND a.message_seq IS NULL) OR
		(a.purpose = 'status' AND a.status_id IS NULL) OR
		(a.purpose = 'studio' AND NOT EXISTS (SELECT 1 FROM studio_items x WHERE x.attachment_id = a.id)) OR
		(a.purpose = 'profile' AND NOT EXISTS (SELECT 1 FROM accounts x WHERE x.avatar = 'att:' || a.id::text)) OR
		(a.purpose = 'community' AND NOT EXISTS (SELECT 1 FROM communities c WHERE c.avatar_attachment_id = a.id)) OR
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
	n, err := s.cleanupSessions(ctx)
	return len(ids) + n, err
}
