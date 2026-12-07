package conversations

import (
	"bytes"
	"context"
	"errors"
	"io"
	"os"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/blobstore"
	"pingo/server/internal/transcode"
)

// Studio media limits: stickers and GIFs are short and small by design.
const (
	StudioClipMaxMs   = 8000    // longest video sticker / GIF
	studioClipMinMs   = 300     // shortest
	maxStudioResultSz = 8 << 20 // produced clip size cap
)

// StudioAccess decides who may download Studio media (studio module).
type StudioAccess interface {
	CanViewStudioAsset(ctx context.Context, viewer, attachmentID uuid.UUID) (bool, error)
}

// SetStudioAccess wires the studio module in.
func (s *Service) SetStudioAccess(a StudioAccess) { s.studioAccess = a }

// FFmpegAvailable reports whether server-side video processing is enabled.
func (s *Service) FFmpegAvailable() bool { return s.ffmpeg.Available() }

// AttachmentInfos returns metadata for the given attachments (any purpose).
func (s *Service) AttachmentInfos(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]AttachmentInfo, error) {
	return s.attachmentInfos(ctx, ids, "")
}

// OwnStudioAttachment returns a Studio attachment uploaded by owner.
func (s *Service) OwnStudioAttachment(ctx context.Context, owner, id uuid.UUID) (AttachmentInfo, error) {
	m, err := s.attachmentInfos(ctx, []uuid.UUID{id}, "AND purpose = 'studio' AND uploader_account_id = '"+owner.String()+"'")
	if err != nil {
		return AttachmentInfo{}, err
	}
	a, ok := m[id]
	if !ok {
		return AttachmentInfo{}, errAttachmentNotFound
	}
	return a, nil
}

type blobRow struct {
	kind, mime, storageKey, quality                        string
	filename, previewKey, origKey, origMime, lowKey, codec *string
	size                                                   int64
	origSize                                               *int64
	width, height, duration                                *int
	sha                                                    []byte
}

// CopyAttachment duplicates an attachment's blobs into a new row owned by owner: into a
// conversation (purpose 'message', linked when the message is sent) when convID is set,
// otherwise into the owner's Studio library. Copies keep deletion independent.
func (s *Service) CopyAttachment(ctx context.Context, srcID, owner uuid.UUID, convID *uuid.UUID) (AttachmentInfo, error) {
	var b blobRow
	err := s.pool.QueryRow(ctx, `SELECT kind, mime, storage_key, quality, filename, preview_key, original_key, original_mime, low_key, codec,
		size_bytes, original_size, width, height, duration_ms, sha256 FROM attachments WHERE id = $1 AND deleted_at IS NULL`, srcID).
		Scan(&b.kind, &b.mime, &b.storageKey, &b.quality, &b.filename, &b.previewKey, &b.origKey, &b.origMime, &b.lowKey, &b.codec,
			&b.size, &b.origSize, &b.width, &b.height, &b.duration, &b.sha)
	if errors.Is(err, pgx.ErrNoRows) {
		return AttachmentInfo{}, errAttachmentNotFound
	}
	if err != nil {
		return AttachmentInfo{}, err
	}
	key := blobstore.NewKey()
	var put []string
	cleanup := func() {
		for _, k := range put {
			_ = s.blobs.Delete(k)
		}
	}
	cp := func(from string, to string) error {
		rc, err := s.blobs.Open(from)
		if err != nil {
			return err
		}
		defer rc.Close()
		data, err := io.ReadAll(rc)
		if err != nil {
			return err
		}
		if err := s.blobs.Put(to, data); err != nil {
			return err
		}
		put = append(put, to)
		return nil
	}
	newKey := func(old *string, suffix string) (*string, error) {
		if old == nil {
			return nil, nil
		}
		k := key + suffix
		return &k, cp(*old, k)
	}
	if err := cp(b.storageKey, key); err != nil {
		cleanup()
		return AttachmentInfo{}, err
	}
	pk, err1 := newKey(b.previewKey, ".preview")
	ok, err2 := newKey(b.origKey, ".orig")
	lk, err3 := newKey(b.lowKey, ".low")
	if err := errors.Join(err1, err2, err3); err != nil {
		cleanup()
		return AttachmentInfo{}, err
	}
	purpose := "studio"
	if convID != nil {
		purpose = "message"
	}
	id := uuid.Must(uuid.NewV7())
	_, err = s.pool.Exec(ctx, `INSERT INTO attachments (id, conversation_id, uploader_account_id, kind, purpose, mime, filename, size_bytes, sha256,
		width, height, duration_ms, storage_key, preview_key, quality, original_key, original_mime, original_size, codec, low_key)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19, $20)`,
		id, convID, owner, b.kind, purpose, b.mime, b.filename, b.size, b.sha, b.width, b.height, b.duration, key, pk, b.quality, ok,
		b.origMime, b.origSize, b.codec, lk)
	if err != nil {
		cleanup()
		return AttachmentInfo{}, err
	}
	m, err := s.attachmentInfos(ctx, []uuid.UUID{id}, "")
	return m[id], err
}

// ClipInput selects a segment of a Studio video.
type ClipInput struct {
	StartMs, EndMs int
	Volume         float64 // 0 = mute … 2 = double; ignored for GIFs
	Format         string  // "sticker" (MP4 with sound) | "gif"
}

// Clip cuts a segment from the owner's Studio video with FFmpeg and stores the result as a new
// Studio attachment: an H.264/AAC MP4 sticker (audio kept unless muted) or an animated GIF.
// hasAudio reports whether the produced sticker really carries sound.
func (s *Service) Clip(ctx context.Context, p auth.Principal, srcID uuid.UUID, in ClipInput) (AttachmentInfo, bool, error) {
	if !s.ffmpeg.Available() {
		return AttachmentInfo{}, false, &apperr.Error{Status: 503, Code: "video_processing_unavailable",
			Detail: "Video stickers and GIFs from video need FFmpeg on the server, which isn't enabled"}
	}
	src, err := s.OwnStudioAttachment(ctx, p.AccountID, srcID)
	if err != nil {
		return AttachmentInfo{}, false, err
	}
	if src.Kind != "video" {
		return AttachmentInfo{}, false, apperr.Invalid("not_a_video", "Choose a video to make a clip")
	}
	dur := in.EndMs - in.StartMs
	if in.StartMs < 0 || dur < studioClipMinMs || dur > StudioClipMaxMs || (src.DurationMs != nil && in.StartMs >= *src.DurationMs) {
		return AttachmentInfo{}, false, apperr.Invalid("invalid_range", "Clips must be between 0.3 and 8 seconds long")
	}
	if in.Volume < 0 || in.Volume > 2 {
		return AttachmentInfo{}, false, apperr.Invalid("invalid_volume", "Volume must be between 0 and 200%")
	}
	if in.Format != "sticker" && in.Format != "gif" {
		return AttachmentInfo{}, false, apperr.Invalid("invalid_format", "format must be sticker or gif")
	}
	var key string
	if err := s.pool.QueryRow(ctx, `SELECT storage_key FROM attachments WHERE id = $1`, srcID).Scan(&key); err != nil {
		return AttachmentInfo{}, false, err
	}
	dir, err := s.stagingDir()
	if err != nil {
		return AttachmentInfo{}, false, err
	}
	srcFile, err := os.CreateTemp(dir, "clip-src-*")
	if err != nil {
		return AttachmentInfo{}, false, err
	}
	defer os.Remove(srcFile.Name())
	rc, err := s.blobs.Open(key)
	if err == nil {
		_, err = io.Copy(srcFile, rc)
		rc.Close()
	}
	srcFile.Close()
	if err != nil {
		return AttachmentInfo{}, false, err
	}
	out := srcFile.Name() + ".out"
	defer os.Remove(out)
	opt := transcode.ClipOptions{StartMs: in.StartMs, DurationMs: dur, Volume: in.Volume}
	hasAudio := false
	if in.Format == "gif" {
		err = s.ffmpeg.GIF(ctx, srcFile.Name(), src.Mime, out, opt)
	} else {
		hasAudio, err = s.ffmpeg.Clip(ctx, srcFile.Name(), src.Mime, out, opt)
	}
	if err != nil {
		return AttachmentInfo{}, false, apperr.Invalid("clip_failed", "This video couldn't be converted")
	}
	st, err := os.Stat(out)
	if err != nil || st.Size() == 0 {
		return AttachmentInfo{}, false, apperr.Invalid("clip_failed", "This video couldn't be converted")
	}
	if st.Size() > maxStudioResultSz {
		return AttachmentInfo{}, false, apperr.TooLarge("The clip is too large; choose a shorter segment")
	}
	kind := "video"
	if in.Format == "gif" {
		kind = "image"
	}
	info, err := s.Upload(ctx, p, nil, UploadInput{Kind: kind, Purpose: "studio", StagedPath: out, DurationMs: dur})
	return info, hasAudio, err
}

// UploadStudioBytes stores server-fetched media (e.g. an imported GIF) in the owner's Studio.
func (s *Service) UploadStudioBytes(ctx context.Context, p auth.Principal, data []byte, kind string) (AttachmentInfo, error) {
	path, err := s.StageFrom(bytes.NewReader(data), s.MaxUploadFor(kind))
	if err != nil {
		return AttachmentInfo{}, err
	}
	return s.Upload(ctx, p, nil, UploadInput{Kind: kind, Purpose: "studio", StagedPath: path})
}
