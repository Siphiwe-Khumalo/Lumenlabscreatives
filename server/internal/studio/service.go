// Package studio implements Pingo Studio: personal stickers (still and video-with-sound), GIFs,
// custom chat themes and wallpapers, sticker packs, and sharing them into conversations.
package studio

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/conversations"
)

// Media is the slice of the conversations module Studio needs.
type Media interface {
	OwnStudioAttachment(ctx context.Context, owner, id uuid.UUID) (conversations.AttachmentInfo, error)
	AttachmentInfos(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]conversations.AttachmentInfo, error)
	CopyAttachment(ctx context.Context, srcID, owner uuid.UUID, convID *uuid.UUID) (conversations.AttachmentInfo, error)
	Clip(ctx context.Context, p auth.Principal, srcID uuid.UUID, in conversations.ClipInput) (conversations.AttachmentInfo, bool, error)
	Send(ctx context.Context, p auth.Principal, convID uuid.UUID, in conversations.SendInput) (conversations.Message, bool, error)
	FFmpegAvailable() bool
	UploadStudioBytes(ctx context.Context, p auth.Principal, data []byte, kind string) (conversations.AttachmentInfo, error)
}

type Service struct {
	Flags FeatureFlags
	pool  *pgxpool.Pool
	media Media
	gifs  GIFProvider
}

func NewService(pool *pgxpool.Pool, m Media, gifs GIFProvider) *Service {
	return &Service{pool: pool, media: m, gifs: gifs}
}

var errNF = apperr.NotFound("Not found")

// FeatureFlags is the remote kill switch (appconfig); nil = everything on.
type FeatureFlags interface {
	FeatureGuard(ctx context.Context, account uuid.UUID, key string) error
}

// Item is a creation in a user's library.
type Item struct {
	ID         uuid.UUID                     `json:"id"`
	Kind       string                        `json:"kind"` // sticker | gif | theme | wallpaper
	Name       string                        `json:"name"`
	Attachment *conversations.AttachmentInfo `json:"attachment,omitempty"`
	Data       json.RawMessage               `json:"data"`
	Favourite  bool                          `json:"favourite"`
	LastUsedAt *time.Time                    `json:"last_used_at,omitempty"`
	CreatedAt  time.Time                     `json:"created_at"`
	attID      *uuid.UUID
}

// Pack is a sticker pack.
type Pack struct {
	ID      uuid.UUID   `json:"id"`
	Name    string      `json:"name"`
	IconID  *uuid.UUID  `json:"icon_item_id,omitempty"`
	ItemIDs []uuid.UUID `json:"item_ids"`
}

// Library is everything a user has made or saved.
type Library struct {
	Items       []Item `json:"items"`
	Packs       []Pack `json:"packs"`
	VideoTools  bool   `json:"video_tools"` // FFmpeg on the server: video stickers + GIFs from video
	GIFSearch   bool   `json:"gif_search"`  // an external GIF provider is configured
	GIFProvider string `json:"gif_provider,omitempty"`
}

const itemCols = `id, kind, name, attachment_id, data, favourite, last_used_at, created_at`

func scanItems(rows pgx.Rows) ([]Item, error) {
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (Item, error) {
		var it Item
		err := r.Scan(&it.ID, &it.Kind, &it.Name, &it.attID, &it.Data, &it.Favourite, &it.LastUsedAt, &it.CreatedAt)
		return it, err
	})
}

func (s *Service) attach(ctx context.Context, items []Item) error {
	var ids []uuid.UUID
	for _, it := range items {
		if it.attID != nil {
			ids = append(ids, *it.attID)
		}
	}
	m, err := s.media.AttachmentInfos(ctx, ids)
	if err != nil {
		return err
	}
	for i := range items {
		if items[i].attID != nil {
			if a, ok := m[*items[i].attID]; ok {
				items[i].Attachment = &a
			}
		}
	}
	return nil
}

func (s *Service) Library(ctx context.Context, p auth.Principal) (Library, error) {
	lib := Library{Items: []Item{}, Packs: []Pack{}, VideoTools: s.media.FFmpegAvailable()}
	if s.gifs != nil {
		lib.GIFSearch, lib.GIFProvider = true, s.gifs.Name()
	}
	rows, err := s.pool.Query(ctx, `SELECT `+itemCols+` FROM studio_items WHERE owner_account_id = $1 ORDER BY created_at DESC`, p.AccountID)
	if err != nil {
		return lib, err
	}
	if lib.Items, err = scanItems(rows); err != nil {
		return lib, err
	}
	if err := s.attach(ctx, lib.Items); err != nil {
		return lib, err
	}
	lib.Packs, err = s.packs(ctx, `p.owner_account_id = $1`, p.AccountID)
	return lib, err
}

func (s *Service) packs(ctx context.Context, where string, arg any) ([]Pack, error) {
	rows, err := s.pool.Query(ctx, `SELECT p.id, p.name, p.icon_item_id,
		COALESCE(array_agg(i.item_id ORDER BY i.position, i.item_id) FILTER (WHERE i.item_id IS NOT NULL), '{}')
		FROM sticker_packs p LEFT JOIN sticker_pack_items i ON i.pack_id = p.id WHERE `+where+`
		GROUP BY p.id ORDER BY p.created_at`, arg)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (Pack, error) {
		var pk Pack
		err := r.Scan(&pk.ID, &pk.Name, &pk.IconID, &pk.ItemIDs)
		return pk, err
	})
}

// CreateInput adds an item to the library.
type CreateInput struct {
	Kind         string          `json:"kind"`
	Name         string          `json:"name"`
	AttachmentID *uuid.UUID      `json:"attachment_id"`
	Data         json.RawMessage `json:"data"`
}

func validData(kind string, data json.RawMessage) error {
	if kind != "theme" {
		return nil
	}
	var t struct{ Bubble, Canvas string }
	if json.Unmarshal(data, &t) != nil || !isHex(t.Bubble) || !isHex(t.Canvas) {
		return apperr.Invalid("invalid_theme", "Themes need bubble and canvas colours as #RRGGBB")
	}
	return nil
}

func isHex(s string) bool {
	if len(s) != 7 || s[0] != '#' {
		return false
	}
	for _, c := range strings.ToLower(s[1:]) {
		if !(c >= '0' && c <= '9' || c >= 'a' && c <= 'f') {
			return false
		}
	}
	return true
}

func (s *Service) Create(ctx context.Context, p auth.Principal, in CreateInput) (Item, error) {
	if err := s.guard(ctx, p, in.Kind); err != nil {
		return Item{}, err
	}
	in.Name = strings.TrimSpace(in.Name)
	if len([]rune(in.Name)) > 64 {
		return Item{}, apperr.Invalid("invalid_name", "Name is too long")
	}
	if len(in.Data) == 0 {
		in.Data = json.RawMessage(`{}`)
	}
	if len(in.Data) > 2048 || !json.Valid(in.Data) {
		return Item{}, apperr.Invalid("invalid_data", "Invalid data")
	}
	switch in.Kind {
	case "sticker", "gif", "wallpaper":
		if in.AttachmentID == nil {
			if in.Kind != "wallpaper" {
				return Item{}, apperr.Invalid("attachment_required", "Upload the media first")
			}
		} else {
			a, err := s.media.OwnStudioAttachment(ctx, p.AccountID, *in.AttachmentID)
			if err != nil {
				return Item{}, err
			}
			if in.Kind == "gif" && a.Mime != "image/gif" && a.Kind != "video" {
				return Item{}, apperr.Invalid("not_a_gif", "Choose a GIF file")
			}
			if in.Kind != "gif" && a.Kind != "image" {
				return Item{}, apperr.Invalid("invalid_media", "Choose an image")
			}
		}
	case "theme":
		if in.AttachmentID != nil {
			return Item{}, apperr.Invalid("invalid_media", "Themes have no media")
		}
	default:
		return Item{}, apperr.Invalid("invalid_kind", "kind must be sticker, gif, theme or wallpaper")
	}
	if err := validData(in.Kind, in.Data); err != nil {
		return Item{}, err
	}
	return s.insert(ctx, p.AccountID, in.Kind, in.Name, in.AttachmentID, in.Data)
}

func (s *Service) insert(ctx context.Context, owner uuid.UUID, kind, name string, att *uuid.UUID, data json.RawMessage) (Item, error) {
	id := uuid.Must(uuid.NewV7())
	rows, err := s.pool.Query(ctx, `INSERT INTO studio_items (id, owner_account_id, kind, name, attachment_id, data)
		VALUES ($1, $2, $3, $4, $5, $6) RETURNING `+itemCols, id, owner, kind, name, att, data)
	if err != nil {
		return Item{}, err
	}
	items, err := scanItems(rows)
	if err != nil {
		return Item{}, err
	}
	err = s.attach(ctx, items)
	return items[0], err
}

// ClipRequest turns a segment of an uploaded Studio video into a sticker (with sound) or GIF.
type ClipRequest struct {
	AttachmentID uuid.UUID `json:"attachment_id"`
	StartMs      int       `json:"start_ms"`
	EndMs        int       `json:"end_ms"`
	Volume       *float64  `json:"volume"`
	Format       string    `json:"format"` // sticker | gif
	Name         string    `json:"name"`
}

func (s *Service) Clip(ctx context.Context, p auth.Principal, in ClipRequest) (Item, error) {
	if err := s.guard(ctx, p, in.Format); err != nil {
		return Item{}, err
	}
	vol := 1.0
	if in.Volume != nil {
		vol = *in.Volume
	}
	att, hasAudio, err := s.media.Clip(ctx, p, in.AttachmentID, conversations.ClipInput{StartMs: in.StartMs, EndMs: in.EndMs, Volume: vol, Format: in.Format})
	if err != nil {
		return Item{}, err
	}
	kind := "gif"
	data := json.RawMessage(`{"animated":true}`)
	if in.Format == "sticker" {
		kind = "sticker"
		data, _ = json.Marshal(map[string]any{"animated": true, "sound": hasAudio, "duration_ms": in.EndMs - in.StartMs})
	}
	return s.insert(ctx, p.AccountID, kind, strings.TrimSpace(in.Name), &att.ID, data)
}

// UpdateInput renames or (un)favourites an item.
type UpdateInput struct {
	Name      *string `json:"name"`
	Favourite *bool   `json:"favourite"`
}

func (s *Service) Update(ctx context.Context, p auth.Principal, id uuid.UUID, in UpdateInput) error {
	if in.Name != nil && len([]rune(strings.TrimSpace(*in.Name))) > 64 {
		return apperr.Invalid("invalid_name", "Name is too long")
	}
	tag, err := s.pool.Exec(ctx, `UPDATE studio_items SET name = COALESCE(btrim($3), name), favourite = COALESCE($4, favourite)
		WHERE id = $1 AND owner_account_id = $2`, id, p.AccountID, in.Name, in.Favourite)
	if err == nil && tag.RowsAffected() == 0 {
		err = errNF
	}
	return err
}

func (s *Service) Delete(ctx context.Context, p auth.Principal, id uuid.UUID) error {
	tag, err := s.pool.Exec(ctx, `DELETE FROM studio_items WHERE id = $1 AND owner_account_id = $2`, id, p.AccountID)
	if err == nil && tag.RowsAffected() == 0 {
		err = errNF
	}
	return err // the media becomes an orphan and is erased by maintenance
}

// --- Packs ---

type PackInput struct {
	Name   *string    `json:"name"`
	IconID *uuid.UUID `json:"icon_item_id"`
}

func (s *Service) CreatePack(ctx context.Context, p auth.Principal, name string) (Pack, error) {
	name = strings.TrimSpace(name)
	if name == "" || len([]rune(name)) > 48 {
		return Pack{}, apperr.Invalid("invalid_name", "Pack names are 1–48 characters")
	}
	var n int
	_ = s.pool.QueryRow(ctx, `SELECT count(*) FROM sticker_packs WHERE owner_account_id = $1`, p.AccountID).Scan(&n)
	if n >= 50 {
		return Pack{}, apperr.Invalid("too_many_packs", "You can have up to 50 packs")
	}
	pk := Pack{ID: uuid.Must(uuid.NewV7()), Name: name, ItemIDs: []uuid.UUID{}}
	_, err := s.pool.Exec(ctx, `INSERT INTO sticker_packs (id, owner_account_id, name) VALUES ($1, $2, $3)`, pk.ID, p.AccountID, name)
	return pk, err
}

func (s *Service) ownPack(ctx context.Context, q interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, p auth.Principal, id uuid.UUID) error {
	var x int
	err := q.QueryRow(ctx, `SELECT 1 FROM sticker_packs WHERE id = $1 AND owner_account_id = $2`, id, p.AccountID).Scan(&x)
	if errors.Is(err, pgx.ErrNoRows) {
		return errNF
	}
	return err
}

func (s *Service) UpdatePack(ctx context.Context, p auth.Principal, id uuid.UUID, in PackInput) error {
	if err := s.ownPack(ctx, s.pool, p, id); err != nil {
		return err
	}
	if in.Name != nil {
		n := strings.TrimSpace(*in.Name)
		if n == "" || len([]rune(n)) > 48 {
			return apperr.Invalid("invalid_name", "Pack names are 1–48 characters")
		}
		in.Name = &n
	}
	if in.IconID != nil {
		var x int
		if err := s.pool.QueryRow(ctx, `SELECT 1 FROM sticker_pack_items WHERE pack_id = $1 AND item_id = $2`, id, *in.IconID).Scan(&x); err != nil {
			return apperr.Invalid("invalid_icon", "The icon must be a sticker in this pack")
		}
	}
	_, err := s.pool.Exec(ctx, `UPDATE sticker_packs SET name = COALESCE($2, name), icon_item_id = COALESCE($3, icon_item_id), updated_at = now() WHERE id = $1`,
		id, in.Name, in.IconID)
	return err
}

func (s *Service) DeletePack(ctx context.Context, p auth.Principal, id uuid.UUID) error {
	tag, err := s.pool.Exec(ctx, `DELETE FROM sticker_packs WHERE id = $1 AND owner_account_id = $2`, id, p.AccountID)
	if err == nil && tag.RowsAffected() == 0 {
		err = errNF
	}
	return err
}

func (s *Service) SetPackItem(ctx context.Context, p auth.Principal, packID, itemID uuid.UUID, add bool) error {
	if err := s.ownPack(ctx, s.pool, p, packID); err != nil {
		return err
	}
	if !add {
		_, err := s.pool.Exec(ctx, `DELETE FROM sticker_pack_items WHERE pack_id = $1 AND item_id = $2`, packID, itemID)
		return err
	}
	var kind string
	if err := s.pool.QueryRow(ctx, `SELECT kind FROM studio_items WHERE id = $1 AND owner_account_id = $2`, itemID, p.AccountID).Scan(&kind); err != nil {
		return errNF
	}
	if kind != "sticker" && kind != "gif" {
		return apperr.Invalid("invalid_item", "Only stickers and GIFs go in packs")
	}
	var n int
	_ = s.pool.QueryRow(ctx, `SELECT count(*) FROM sticker_pack_items WHERE pack_id = $1`, packID).Scan(&n)
	if n >= 120 {
		return apperr.Invalid("pack_full", "A pack holds up to 120 stickers")
	}
	_, err := s.pool.Exec(ctx, `INSERT INTO sticker_pack_items (pack_id, item_id, position) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`, packID, itemID, n)
	return err
}

// --- Sending & sharing ---

// SendItem sends a sticker or GIF into a conversation: the media is copied into the
// conversation (so members' access follows the normal message rules) and sent as a message.
func (s *Service) SendItem(ctx context.Context, p auth.Principal, convID, itemID, clientMsgID uuid.UUID) (conversations.Message, error) {
	var kind string
	var att *uuid.UUID
	var data json.RawMessage
	err := s.pool.QueryRow(ctx, `SELECT kind, attachment_id, data FROM studio_items WHERE id = $1 AND owner_account_id = $2`, itemID, p.AccountID).
		Scan(&kind, &att, &data)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && att == nil) {
		return conversations.Message{}, errNF
	}
	if err != nil {
		return conversations.Message{}, err
	}
	if kind != "sticker" && kind != "gif" {
		return conversations.Message{}, apperr.Invalid("invalid_item", "Only stickers and GIFs can be sent")
	}
	cp, err := s.media.CopyAttachment(ctx, *att, p.AccountID, &convID)
	if err != nil {
		return conversations.Message{}, err
	}
	var meta struct {
		Sound bool `json:"sound"`
	}
	_ = json.Unmarshal(data, &meta)
	payload, _ := json.Marshal(map[string]any{"v": 1, "type": kind, "sound": meta.Sound})
	m, _, err := s.media.Send(ctx, p, convID, conversations.SendInput{ClientMsgID: clientMsgID, Envelope: "plain-v0", Payload: payload, AttachmentID: &cp.ID})
	if err == nil {
		_, _ = s.pool.Exec(ctx, `UPDATE studio_items SET last_used_at = now() WHERE id = $1`, itemID)
	}
	return m, err
}

// ShareInput shares a pack or a theme/wallpaper/sticker into a conversation.
type ShareInput struct {
	ConversationID uuid.UUID  `json:"conversation_id"`
	ClientMsgID    uuid.UUID  `json:"client_msg_id"`
	PackID         *uuid.UUID `json:"pack_id"`
	ItemID         *uuid.UUID `json:"item_id"`
}

func (s *Service) Share(ctx context.Context, p auth.Principal, in ShareInput) (conversations.Message, error) {
	if (in.PackID == nil) == (in.ItemID == nil) {
		return conversations.Message{}, apperr.Invalid("invalid_share", "Share either a pack or an item")
	}
	var name, typ, kind string
	if in.PackID != nil {
		if err := s.pool.QueryRow(ctx, `SELECT name FROM sticker_packs WHERE id = $1 AND owner_account_id = $2`, *in.PackID, p.AccountID).Scan(&name); err != nil {
			return conversations.Message{}, errNF
		}
		typ, kind = "pack", "pack"
	} else {
		if err := s.pool.QueryRow(ctx, `SELECT name, kind FROM studio_items WHERE id = $1 AND owner_account_id = $2`, *in.ItemID, p.AccountID).Scan(&name, &kind); err != nil {
			return conversations.Message{}, errNF
		}
		typ = "creation"
	}
	if strings.TrimSpace(name) == "" {
		name = map[string]string{"sticker": "Sticker", "gif": "GIF", "theme": "Chat theme", "wallpaper": "Wallpaper", "pack": "Sticker pack"}[kind]
	}
	shareID := uuid.Must(uuid.NewV7())
	// The share row is written first; Send checks membership, and a failed send leaves a share
	// nobody can reach (it is only addressable through the message).
	if _, err := s.pool.Exec(ctx, `INSERT INTO studio_shares (id, pack_id, item_id, conversation_id, shared_by) VALUES ($1, $2, $3, $4, $5)`,
		shareID, in.PackID, in.ItemID, in.ConversationID, p.AccountID); err != nil {
		return conversations.Message{}, err
	}
	payload, _ := json.Marshal(map[string]any{"v": 1, "type": typ, "text": name, "ref": shareID, "kind": kind})
	m, _, err := s.media.Send(ctx, p, in.ConversationID, conversations.SendInput{ClientMsgID: in.ClientMsgID, Envelope: "plain-v0", Payload: payload})
	if err != nil {
		_, _ = s.pool.Exec(ctx, `DELETE FROM studio_shares WHERE id = $1`, shareID)
	}
	return m, err
}

// SharePreview is what a conversation member sees for a shared pack or creation.
type SharePreview struct {
	ID       uuid.UUID `json:"id"`
	Kind     string    `json:"kind"` // pack | sticker | gif | theme | wallpaper
	Name     string    `json:"name"`
	SharedBy uuid.UUID `json:"shared_by"`
	Items    []Item    `json:"items"`
	Saved    bool      `json:"saved"`
}

// canViewShare: the viewer is an active member of the conversation it was shared into.
func (s *Service) shareFor(ctx context.Context, viewer, shareID uuid.UUID) (pack, item *uuid.UUID, by uuid.UUID, err error) {
	err = s.pool.QueryRow(ctx, `SELECT sh.pack_id, sh.item_id, sh.shared_by FROM studio_shares sh
		JOIN conversation_members m ON m.conversation_id = sh.conversation_id AND m.account_id = $2 AND m.state = 'active'
		WHERE sh.id = $1`, shareID, viewer).Scan(&pack, &item, &by)
	if errors.Is(err, pgx.ErrNoRows) {
		err = errNF
	}
	return
}

func (s *Service) Preview(ctx context.Context, p auth.Principal, shareID uuid.UUID) (SharePreview, error) {
	pack, item, by, err := s.shareFor(ctx, p.AccountID, shareID)
	if err != nil {
		return SharePreview{}, err
	}
	pv := SharePreview{ID: shareID, SharedBy: by}
	var rows pgx.Rows
	if pack != nil {
		if err := s.pool.QueryRow(ctx, `SELECT name FROM sticker_packs WHERE id = $1`, *pack).Scan(&pv.Name); err != nil {
			return pv, errNF
		}
		pv.Kind = "pack"
		rows, err = s.pool.Query(ctx, `SELECT `+prefixed("i.")+` FROM sticker_pack_items pi JOIN studio_items i ON i.id = pi.item_id
			WHERE pi.pack_id = $1 ORDER BY pi.position, pi.item_id`, *pack)
	} else {
		rows, err = s.pool.Query(ctx, `SELECT `+itemCols+` FROM studio_items WHERE id = $1`, *item)
	}
	if err != nil {
		return pv, err
	}
	if pv.Items, err = scanItems(rows); err != nil {
		return pv, err
	}
	if pack == nil {
		if len(pv.Items) == 0 {
			return pv, errNF
		}
		pv.Kind, pv.Name = pv.Items[0].Kind, pv.Items[0].Name
	}
	for i := range pv.Items {
		pv.Items[i].Favourite, pv.Items[i].LastUsedAt = false, nil // owner-private fields
	}
	_ = s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM studio_items WHERE owner_account_id = $1 AND data->>'saved_from' = $2)`,
		p.AccountID, shareID.String()).Scan(&pv.Saved)
	return pv, s.attach(ctx, pv.Items)
}

func prefixed(pfx string) string {
	parts := strings.Split(itemCols, ", ")
	for i := range parts {
		parts[i] = pfx + parts[i]
	}
	return strings.Join(parts, ", ")
}

// Save copies a shared pack or creation (with its media) into the viewer's library.
func (s *Service) Save(ctx context.Context, p auth.Principal, shareID uuid.UUID) (SharePreview, error) {
	pv, err := s.Preview(ctx, p, shareID)
	if err != nil {
		return pv, err
	}
	if pv.Saved {
		return pv, apperr.Conflict("already_saved", "Already in your Studio")
	}
	var newPack *Pack
	if pv.Kind == "pack" {
		pk, err := s.CreatePack(ctx, p, pv.Name)
		if err != nil {
			return pv, err
		}
		newPack = &pk
	}
	for _, it := range pv.Items {
		var att *uuid.UUID
		if it.Attachment != nil {
			cp, err := s.media.CopyAttachment(ctx, it.Attachment.ID, p.AccountID, nil)
			if err != nil {
				return pv, err
			}
			att = &cp.ID
		}
		var data map[string]any
		_ = json.Unmarshal(it.Data, &data)
		if data == nil {
			data = map[string]any{}
		}
		data["saved_from"] = shareID.String()
		raw, _ := json.Marshal(data)
		ni, err := s.insert(ctx, p.AccountID, it.Kind, it.Name, att, raw)
		if err != nil {
			return pv, err
		}
		if newPack != nil {
			if err := s.SetPackItem(ctx, p, newPack.ID, ni.ID, true); err != nil {
				return pv, err
			}
		}
	}
	pv.Saved = true
	return pv, nil
}

// Shared lists packs and creations shared with the user by others (newest first).
func (s *Service) Shared(ctx context.Context, p auth.Principal) ([]SharePreview, error) {
	rows, err := s.pool.Query(ctx, `SELECT sh.id FROM studio_shares sh
		JOIN conversation_members m ON m.conversation_id = sh.conversation_id AND m.account_id = $1 AND m.state = 'active'
		WHERE sh.shared_by <> $1 ORDER BY sh.created_at DESC LIMIT 50`, p.AccountID)
	if err != nil {
		return nil, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return nil, err
	}
	out := []SharePreview{}
	for _, id := range ids {
		if pv, err := s.Preview(ctx, p, id); err == nil {
			out = append(out, pv)
		}
	}
	return out, nil
}

// CanViewStudioAsset implements conversations.StudioAccess: Studio media are visible to their
// owner (checked by the caller) and to members of a conversation they were shared into.
func (s *Service) CanViewStudioAsset(ctx context.Context, viewer, attachmentID uuid.UUID) (bool, error) {
	var ok bool
	err := s.pool.QueryRow(ctx, `SELECT EXISTS (
		SELECT 1 FROM studio_items i
		JOIN studio_shares sh ON sh.item_id = i.id OR sh.pack_id IN (SELECT pack_id FROM sticker_pack_items WHERE item_id = i.id)
		JOIN conversation_members m ON m.conversation_id = sh.conversation_id AND m.account_id = $2 AND m.state = 'active'
		WHERE i.attachment_id = $1)`, attachmentID, viewer).Scan(&ok)
	return ok, err
}

// SearchGIFs queries the external provider ("" = trending).
func (s *Service) SearchGIFs(ctx context.Context, q string) ([]ExternalGIF, error) {
	if s.gifs == nil {
		return nil, &apperr.Error{Status: 501, Code: "gif_provider_not_configured", Detail: "GIF search isn't set up on this server"}
	}
	q = strings.TrimSpace(q)
	if len(q) > 50 {
		q = q[:50]
	}
	res, err := s.gifs.Search(ctx, q, 24)
	if err != nil {
		return nil, &apperr.Error{Status: 502, Code: "gif_provider_error", Detail: "GIF search is unavailable right now"}
	}
	return res, nil
}

// ImportGIF downloads a provider GIF into the user's library (so chats never hotlink the provider).
func (s *Service) ImportGIF(ctx context.Context, p auth.Principal, id string) (Item, error) {
	if s.gifs == nil {
		return Item{}, &apperr.Error{Status: 501, Code: "gif_provider_not_configured", Detail: "GIF search isn't set up on this server"}
	}
	if id == "" || len(id) > 64 {
		return Item{}, apperr.Invalid("invalid_id", "Invalid GIF")
	}
	data, err := s.gifs.Fetch(ctx, id)
	if err != nil {
		return Item{}, &apperr.Error{Status: 502, Code: "gif_provider_error", Detail: "Couldn't download that GIF"}
	}
	att, err := s.media.UploadStudioBytes(ctx, p, data, "image")
	if err != nil {
		return Item{}, err
	}
	raw, _ := json.Marshal(map[string]any{"animated": true, "source": s.gifs.Name()})
	return s.insert(ctx, p.AccountID, "gif", "", &att.ID, raw)
}

// guard applies the Studio kill switches: studio overall, then sticker/GIF creation.
func (s *Service) guard(ctx context.Context, p auth.Principal, kind string) error {
	if s.Flags == nil {
		return nil
	}
	if err := s.Flags.FeatureGuard(ctx, p.AccountID, "studio"); err != nil {
		return err
	}
	switch kind {
	case "sticker":
		return s.Flags.FeatureGuard(ctx, p.AccountID, "sticker_creation")
	case "gif":
		return s.Flags.FeatureGuard(ctx, p.AccountID, "gif_creation")
	case "theme", "wallpaper":
		return s.Flags.FeatureGuard(ctx, p.AccountID, "customisation")
	}
	return nil
}
