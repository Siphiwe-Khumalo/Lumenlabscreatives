package conversations

import (
	"context"
	"io"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
)

// UploadStatusFile stores a complete status photo or video read from body, uploaded on behalf of
// accountID. Used by the admin page to post official statuses; the attachment is linked when
// the status is posted.
func (s *Service) UploadStatusFile(ctx context.Context, accountID uuid.UUID, body io.Reader, kind string) (AttachmentInfo, error) {
	if kind != "image" && kind != "video" {
		return AttachmentInfo{}, apperr.Invalid("invalid_kind", "Statuses can contain photos or videos")
	}
	path, err := s.StageFrom(body, s.MaxUploadFor(kind))
	if err != nil {
		return AttachmentInfo{}, err
	}
	return s.Upload(ctx, auth.Principal{AccountID: accountID}, nil, UploadInput{Kind: kind, Purpose: "status", StagedPath: path})
}
