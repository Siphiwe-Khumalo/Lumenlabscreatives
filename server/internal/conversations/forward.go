package conversations

import (
	"context"
	"encoding/json"
	"errors"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
)

// Forward copies a message into another conversation the user can post in. Media is copied
// (the original attachment stays with its own chat's access rules) and the new message is
// marked as forwarded. View-once, deleted, system and Studio share messages can't be forwarded.
func (s *Service) Forward(ctx context.Context, p auth.Principal, srcConv uuid.UUID, seq int64, dstConv, clientMsgID uuid.UUID) (Message, error) {
	mem, err := requireMember(ctx, s.pool, srcConv, p.AccountID, false)
	if err != nil {
		return Message{}, err
	}
	var payload []byte
	var viewOnce, deleted bool
	var msgType string
	var attID *uuid.UUID
	err = s.pool.QueryRow(ctx, `SELECT payload, view_once, deleted_at IS NOT NULL, msg_type, attachment_id FROM messages
		WHERE conversation_id = $1 AND seq = $2 AND seq >= $3`, srcConv, seq, mem.JoinedSeq).Scan(&payload, &viewOnce, &deleted, &msgType, &attID)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && (deleted || msgType != "user")) {
		return Message{}, apperr.NotFound("Message not found")
	}
	if err != nil {
		return Message{}, err
	}
	if viewOnce {
		return Message{}, apperr.Invalid("forward_not_allowed", "View-once messages can't be forwarded")
	}
	var body map[string]any
	if json.Unmarshal(payload, &body) != nil {
		return Message{}, apperr.Invalid("forward_not_allowed", "This message can't be forwarded")
	}
	switch body["type"] {
	case "text", "image", "file", "voice", "video", "sticker", "gif":
	default:
		return Message{}, apperr.Invalid("forward_not_allowed", "This message can't be forwarded")
	}
	delete(body, "status") // status replies don't carry over
	body["fwd"] = true
	newPayload, _ := json.Marshal(body)
	in := SendInput{ClientMsgID: clientMsgID, Envelope: "plain-v0", Payload: newPayload}
	if attID != nil {
		// Must be allowed to post in the destination before anything is copied.
		if _, err := requireMember(ctx, s.pool, dstConv, p.AccountID, false); err != nil {
			return Message{}, err
		}
		cp, err := s.CopyAttachment(ctx, *attID, p.AccountID, &dstConv)
		if err != nil {
			return Message{}, err
		}
		in.AttachmentID = &cp.ID
	}
	m, _, err := s.Send(ctx, p, dstConv, in)
	return m, err
}
