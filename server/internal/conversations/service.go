// Package conversations owns conversations, membership, messages, reactions, receipts,
// attachments metadata and delivery cursors.
//
// Until MLS lands (ADR-004) clients send envelope "plain-v0", which is NOT end-to-end
// encrypted: the server can read it and parses it to validate structure and to extract
// search text (ADR-021, ADR-022). Payloads are never logged.
package conversations

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/blobstore"
	"pingo/server/internal/db"
	"pingo/server/internal/identity"
	"pingo/server/internal/transcode"
)

// Notifier delivers real-time events to all live connections of the given accounts.
type Notifier interface {
	Notify(accountIDs []uuid.UUID, event any)
}

// UserLookup resolves usernames (implemented by identity.Service).
type UserLookup interface {
	UserByUsername(ctx context.Context, username string) (identity.PublicUser, error)
}

// Service implements conversation and messaging use cases.
type Service struct {
	Blocks          BlockChecker      // who blocked whom (identity module); nil = no blocking
	ffmpeg          *transcode.FFmpeg // optional: video posters and low renditions
	statusAccess    StatusAccess      // decides who may download status media (stories module)
	communityAccess CommunityAccess   // community images (communities module)
	profileAccess   ProfileAccess     // profile photos (identity module)
	studioAccess    StudioAccess      // Studio stickers, GIFs and wallpapers (studio module)
	retention       Retention         // chat media retention (zero = keep forever)
	bg              sync.WaitGroup    // background renditions (waited for in tests)
	pool            *pgxpool.Pool
	users           UserLookup
	notify          Notifier
	blobs           blobstore.Store
	maxPayloadBytes int
	maxUploadBytes  int
	now             func() time.Time
}

// NewService constructs the service.
func NewService(pool *pgxpool.Pool, users UserLookup, n Notifier, blobs blobstore.Store, maxPayloadBytes, maxUploadBytes int) *Service {
	return &Service{pool: pool, users: users, notify: n, blobs: blobs, maxPayloadBytes: maxPayloadBytes, maxUploadBytes: maxUploadBytes, now: time.Now}
}

const (
	maxGroupMembers   = 256
	editWindow        = 24 * time.Hour
	maxTextRunes      = 8000
	maxCaptionRunes   = 2000
	maxReactionsPerMe = 12 // distinct emojis one person may put on one message
)

// Member is a conversation participant as seen by other members.
type Member struct {
	AccountID    uuid.UUID `json:"account_id"`
	Username     string    `json:"username"`
	DisplayName  string    `json:"display_name"`
	Avatar       *string   `json:"avatar,omitempty"`
	Role         string    `json:"role"`  // owner | admin | member
	State        string    `json:"state"` // active | requested (invited / message request)
	DeliveredSeq int64     `json:"delivered_seq"`
	ReadSeq      int64     `json:"read_seq"`
}

// Reaction groups the people who reacted with one emoji.
type Reaction struct {
	Emoji      string      `json:"emoji"`
	AccountIDs []uuid.UUID `json:"account_ids"`
}

// AttachmentInfo is attachment metadata embedded in messages. Bytes are fetched separately
// through GET /v1/attachments/{id} (membership-checked).
type AttachmentInfo struct {
	ID         uuid.UUID `json:"id"`
	Kind       string    `json:"kind"` // image | file | voice | video
	Mime       string    `json:"mime"`
	Filename   string    `json:"filename,omitempty"`
	SizeBytes  int64     `json:"size_bytes"`
	Width      *int      `json:"width,omitempty"`
	Height     *int      `json:"height,omitempty"`
	DurationMs *int      `json:"duration_ms,omitempty"`
	HasPreview bool      `json:"has_preview"`
	// Media quality (ADR-024): "hd" or "original". With "original", GET …/original returns the
	// sender's file (location metadata removed, pixels/frames untouched).
	Quality      string `json:"quality,omitempty"`
	HasOriginal  bool   `json:"has_original,omitempty"`
	OriginalMime string `json:"original_mime,omitempty"`
	OriginalSize *int64 `json:"original_size_bytes,omitempty"`
	HasLow       bool   `json:"has_low,omitempty"` // ≤ 480p rendition for slow networks (video)
	// Expired: removed from the server by media retention; only devices that saved it have it.
	Expired bool   `json:"expired,omitempty"`
	Codec   string `json:"codec,omitempty"`
}

// ReplyRef is the quoted original of a reply.
type ReplyRef struct {
	Seq            int64      `json:"seq"`
	SenderID       *uuid.UUID `json:"sender_id,omitempty"`
	Payload        []byte     `json:"payload,omitempty"`
	AttachmentKind string     `json:"attachment_kind,omitempty"`
	Deleted        bool       `json:"deleted,omitempty"`
	Unavailable    bool       `json:"unavailable,omitempty"` // before the viewer joined, or gone
}

// Message is a stored message. Payload is base64 in JSON; empty once deleted.
type Message struct {
	ConversationID uuid.UUID       `json:"conversation_id"`
	Seq            int64           `json:"seq"`
	Rev            int64           `json:"rev"`
	ClientMsgID    uuid.UUID       `json:"client_msg_id"`
	SenderID       uuid.UUID       `json:"sender_id"`
	Type           string          `json:"type"` // user | system
	Envelope       string          `json:"envelope"`
	Payload        []byte          `json:"payload"`
	CreatedAt      time.Time       `json:"created_at"`
	EditedAt       *time.Time      `json:"edited_at,omitempty"`
	DeletedAt      *time.Time      `json:"deleted_at,omitempty"`
	DeletedBy      *uuid.UUID      `json:"deleted_by,omitempty"`
	ReplyTo        *ReplyRef       `json:"reply_to,omitempty"`
	Attachment     *AttachmentInfo `json:"attachment,omitempty"`
	Reactions      []Reaction      `json:"reactions"`
	// View-once: Payload is withheld everywhere except POST …/open (once per recipient).
	ViewOnce     bool   `json:"view_once,omitempty"`
	ViewOnceKind string `json:"view_once_kind,omitempty"` // text | image | video | voice
	Viewed       bool   `json:"viewed,omitempty"`         // the viewer has opened it
	Opened       bool   `json:"opened,omitempty"`         // a recipient has opened it (for the sender)
}

// Conversation is the caller's view of a conversation.
type Conversation struct {
	ID                 uuid.UUID  `json:"id"`
	Kind               string     `json:"kind"` // direct | group
	Title              *string    `json:"title,omitempty"`
	AvatarAttachmentID *uuid.UUID `json:"avatar_attachment_id,omitempty"`
	MyState            string     `json:"my_state"`    // active | requested
	PostPolicy         string     `json:"post_policy"` // everyone | admins (announcement channels)
	MyRole             string     `json:"my_role"`
	MyJoinedSeq        int64      `json:"my_joined_seq"`
	MyReadSeq          int64      `json:"my_read_seq"`
	UnreadCount        int64      `json:"unread_count"`
	// Per-person settings (only the caller's own).
	PinnedAt     *time.Time `json:"pinned_at,omitempty"`
	MutedUntil   *time.Time `json:"muted_until,omitempty"` // year 9999 = until turned off
	MarkedUnread bool       `json:"marked_unread,omitempty"`
	HeadSeq      int64      `json:"head_seq"`
	HeadRev      int64      `json:"head_rev"`
	UpdatedAt    time.Time  `json:"updated_at"`
	Members      []Member   `json:"members"`
	// FormerMembers names people who left or were removed, so history can still attribute their
	// messages. They receive no events and have no access (only id and display name are exposed).
	FormerMembers []FormerMember `json:"former_members,omitempty"`
	LastMessage   *Message       `json:"last_message,omitempty"`
}

// FormerMember is a past participant of a group, shown only as a name in history.
type FormerMember struct {
	AccountID   uuid.UUID `json:"account_id"`
	DisplayName string    `json:"display_name"`
}

var errNotFound = apperr.NotFound("Conversation not found")
var errMessageNotFound = apperr.NotFound("Message not found")

type querier interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

type membership struct {
	State, Role, Kind string
	JoinedSeq         int64
	PostPolicy        string // channels: "everyone" | "admins" (announcements)
}

func (m membership) isAdmin() bool { return m.Role == "owner" || m.Role == "admin" }

// requireMember returns the caller's membership, locking the row when forUpdate.
// Non-members (and former members) get 404 so conversation existence is not leaked.
func requireMember(ctx context.Context, q querier, convID, accountID uuid.UUID, forUpdate bool) (membership, error) {
	sql := `SELECT m.state, m.role, c.kind, m.joined_seq, c.post_policy FROM conversation_members m JOIN conversations c ON c.id = m.conversation_id
		WHERE m.conversation_id = $1 AND m.account_id = $2 AND m.state IN ('active','requested')`
	if forUpdate {
		sql += ` FOR UPDATE OF m`
	}
	var m membership
	err := q.QueryRow(ctx, sql, convID, accountID).Scan(&m.State, &m.Role, &m.Kind, &m.JoinedSeq, &m.PostPolicy)
	if errors.Is(err, pgx.ErrNoRows) {
		return m, errNotFound
	}
	return m, err
}

// requireActive is requireMember for actions that need an accepted membership.
func requireActive(ctx context.Context, q querier, convID, accountID uuid.UUID, forUpdate bool) (membership, error) {
	m, err := requireMember(ctx, q, convID, accountID, forUpdate)
	if err == nil && m.State != "active" {
		return m, apperr.Forbidden("forbidden", "Accept the invitation first")
	}
	return m, err
}

// --- message queries ---

const msgCols = `m.conversation_id, m.seq, m.rev, m.client_msg_id, m.sender_account_id, m.msg_type, m.envelope, m.payload, m.created_at,
	m.edited_at, m.deleted_at, m.deleted_by, m.reply_to_seq,
	(r.seq IS NOT NULL), r.sender_account_id, r.payload, (r.deleted_at IS NOT NULL), ra.kind,
	a.id, a.kind, a.mime, a.filename, a.size_bytes, a.width, a.height, a.duration_ms, (a.preview_key IS NOT NULL),
	a.quality, a.original_mime, COALESCE(a.original_size, a.size_bytes), (a.low_key IS NOT NULL), a.codec, (a.expired_at IS NOT NULL),
	m.view_once,
	EXISTS (SELECT 1 FROM message_views v WHERE v.conversation_id = m.conversation_id AND v.seq = m.seq AND v.account_id = me.account_id),
	EXISTS (SELECT 1 FROM message_views v WHERE v.conversation_id = m.conversation_id AND v.seq = m.seq AND v.account_id IS DISTINCT FROM m.sender_account_id)`

// msgFrom joins the viewer's membership ($1 = viewer account id) so history before the
// viewer joined is never returned, including inside reply previews. Callers must check
// membership state (requireMember) before using it.
func msgFrom(where string) string {
	return ` FROM messages m
	JOIN conversation_members me ON me.conversation_id = m.conversation_id AND me.account_id = $1
	LEFT JOIN messages r ON r.conversation_id = m.conversation_id AND r.seq = m.reply_to_seq AND r.seq >= me.joined_seq
	LEFT JOIN attachments ra ON ra.id = r.attachment_id AND r.deleted_at IS NULL
	LEFT JOIN attachments a ON a.id = m.attachment_id AND m.deleted_at IS NULL
	WHERE m.seq >= me.joined_seq AND ` + where
}

// fillQuality sets the media-quality fields of an attachment read from the database.
func fillQuality(a *AttachmentInfo, quality, origMime *string, origSize *int64, low bool, codec *string) {
	if quality != nil {
		a.Quality = *quality
	}
	if a.Quality == "original" {
		a.HasOriginal, a.OriginalMime, a.OriginalSize = true, a.Mime, origSize
		if origMime != nil {
			a.OriginalMime = *origMime
		}
	}
	a.HasLow = low
	if codec != nil {
		a.Codec = *codec
	}
}

func scanMessage(row pgx.CollectableRow) (Message, error) {
	var m Message
	var sender, deletedBy, rSender, aID *uuid.UUID
	var replySeq *int64
	var rFound, rDeleted bool
	var rPayload []byte
	var raKind, aKind, aMime, aFilename *string
	var aSize *int64
	var aW, aH, aDur *int
	var aPreview, aLow bool
	var aQuality, aOrigMime, aCodec *string
	var aOrigSize *int64
	var aExpired *bool
	var viewed, opened bool
	err := row.Scan(&m.ConversationID, &m.Seq, &m.Rev, &m.ClientMsgID, &sender, &m.Type, &m.Envelope, &m.Payload, &m.CreatedAt,
		&m.EditedAt, &m.DeletedAt, &deletedBy, &replySeq, &rFound, &rSender, &rPayload, &rDeleted, &raKind,
		&aID, &aKind, &aMime, &aFilename, &aSize, &aW, &aH, &aDur, &aPreview,
		&aQuality, &aOrigMime, &aOrigSize, &aLow, &aCodec, &aExpired, &m.ViewOnce, &viewed, &opened)
	if err != nil {
		return m, err
	}
	if sender != nil {
		m.SenderID = *sender
	}
	m.DeletedBy = deletedBy
	if replySeq != nil {
		ref := &ReplyRef{Seq: *replySeq}
		switch {
		case !rFound:
			ref.Unavailable = true
		case rDeleted:
			ref.Deleted, ref.SenderID = true, rSender
		default:
			ref.SenderID, ref.Payload = rSender, rPayload
			if raKind != nil {
				ref.AttachmentKind = *raKind
			}
		}
		m.ReplyTo = ref
	}
	if aID != nil {
		m.Attachment = &AttachmentInfo{ID: *aID, Kind: *aKind, Mime: *aMime, SizeBytes: *aSize, Width: aW, Height: aH, DurationMs: aDur, HasPreview: aPreview}
		if aFilename != nil {
			m.Attachment.Filename = *aFilename
		}
		fillQuality(m.Attachment, aQuality, aOrigMime, aOrigSize, aLow, aCodec)
		m.Attachment.Expired = aExpired != nil && *aExpired
	}
	m.Reactions = []Reaction{}
	if m.ViewOnce {
		m.Viewed, m.Opened = viewed, opened
		m.ViewOnceKind = "text"
		if m.Attachment != nil {
			m.ViewOnceKind = m.Attachment.Kind
		}
		m.Payload = []byte(`{"v":1,"type":"view_once"}`) // never in history or realtime
	}
	return m, nil
}

// fetch runs a message query ($1 must be the viewer) and attaches reactions.
func fetch(ctx context.Context, q querier, sql string, args ...any) ([]Message, error) {
	rows, err := q.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	msgs, err := pgx.CollectRows(rows, scanMessage)
	if err != nil || len(msgs) == 0 {
		if msgs == nil {
			msgs = []Message{}
		}
		return msgs, err
	}
	convs := make([]uuid.UUID, len(msgs))
	seqs := make([]int64, len(msgs))
	type key struct {
		c uuid.UUID
		s int64
	}
	idx := make(map[key]int, len(msgs))
	for i, m := range msgs {
		convs[i], seqs[i] = m.ConversationID, m.Seq
		idx[key{m.ConversationID, m.Seq}] = i
	}
	rrows, err := q.Query(ctx, `SELECT x.conversation_id, x.seq, x.emoji, x.account_id FROM message_reactions x
		JOIN unnest($1::uuid[], $2::bigint[]) AS k(c, s) ON k.c = x.conversation_id AND k.s = x.seq
		ORDER BY x.created_at, x.account_id`, convs, seqs)
	if err != nil {
		return nil, err
	}
	defer rrows.Close()
	for rrows.Next() {
		var c, acc uuid.UUID
		var s int64
		var emoji string
		if err := rrows.Scan(&c, &s, &emoji, &acc); err != nil {
			return nil, err
		}
		m := &msgs[idx[key{c, s}]]
		found := false
		for i := range m.Reactions {
			if m.Reactions[i].Emoji == emoji {
				m.Reactions[i].AccountIDs = append(m.Reactions[i].AccountIDs, acc)
				found = true
			}
		}
		if !found {
			m.Reactions = append(m.Reactions, Reaction{Emoji: emoji, AccountIDs: []uuid.UUID{acc}})
		}
	}
	return msgs, rrows.Err()
}

func fetchOne(ctx context.Context, q querier, viewer, convID uuid.UUID, seq int64) (Message, error) {
	ms, err := fetch(ctx, q, `SELECT `+msgCols+msgFrom(`m.conversation_id = $2 AND m.seq = $3`), viewer, convID, seq)
	if err != nil {
		return Message{}, err
	}
	if len(ms) == 0 {
		return Message{}, errMessageNotFound
	}
	return ms[0], nil
}

// --- conversations ---

// CreateDirect returns the 1:1 conversation with username, creating it if needed.
// The other person sees it as a message request until they accept or reply (FR-ID-13).
func (s *Service) CreateDirect(ctx context.Context, p auth.Principal, username string) (Conversation, error) {
	target, err := s.users.UserByUsername(ctx, username)
	if err != nil {
		return Conversation{}, err
	}
	if target.ID == p.AccountID {
		return s.selfChat(ctx, p)
	}
	if s.Blocks != nil {
		if iBlocked, theyBlocked, err := s.Blocks.BlockState(ctx, p.AccountID, target.ID); err != nil {
			return Conversation{}, err
		} else if theyBlocked {
			return Conversation{}, apperr.NotFound("User not found")
		} else if iBlocked {
			return Conversation{}, apperr.Forbidden("blocked", "You blocked this person. Unblock them to chat.")
		}
	}
	a, b := p.AccountID.String(), target.ID.String()
	if b < a {
		a, b = b, a
	}
	key := a + ":" + b
	var convID uuid.UUID
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		err := tx.QueryRow(ctx, `INSERT INTO conversations (id, kind, direct_key, created_by) VALUES ($1, 'direct', $2, $3)
			ON CONFLICT (direct_key) DO NOTHING RETURNING id`, uuid.Must(uuid.NewV7()), key, p.AccountID).Scan(&convID)
		if errors.Is(err, pgx.ErrNoRows) {
			err = tx.QueryRow(ctx, `SELECT id FROM conversations WHERE direct_key = $1`, key).Scan(&convID)
		}
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO conversation_members (conversation_id, account_id, state) VALUES ($1, $2, 'active'), ($1, $3, 'requested')
			ON CONFLICT (conversation_id, account_id) DO NOTHING`, convID, p.AccountID, target.ID); err != nil {
			return err
		}
		// Opening a conversation that was a request *to* me accepts it.
		_, err = tx.Exec(ctx, `UPDATE conversation_members SET state = 'active' WHERE conversation_id = $1 AND account_id = $2 AND state = 'requested'`, convID, p.AccountID)
		return err
	})
	if err != nil {
		return Conversation{}, err
	}
	return s.Get(ctx, p, convID)
}

// selfChat is "Message yourself": a one-person chat for notes, links and files.
func (s *Service) selfChat(ctx context.Context, p auth.Principal) (Conversation, error) {
	key := "self:" + p.AccountID.String()
	var convID uuid.UUID
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		err := tx.QueryRow(ctx, `INSERT INTO conversations (id, kind, direct_key, created_by) VALUES ($1, 'direct', $2, $3)
			ON CONFLICT (direct_key) DO NOTHING RETURNING id`, uuid.Must(uuid.NewV7()), key, p.AccountID).Scan(&convID)
		if errors.Is(err, pgx.ErrNoRows) {
			err = tx.QueryRow(ctx, `SELECT id FROM conversations WHERE direct_key = $1`, key).Scan(&convID)
		}
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `INSERT INTO conversation_members (conversation_id, account_id, state) VALUES ($1, $2, 'active')
			ON CONFLICT (conversation_id, account_id) DO NOTHING`, convID, p.AccountID)
		return err
	})
	if err != nil {
		return Conversation{}, err
	}
	return s.Get(ctx, p, convID)
}

// BlockChecker tells whether either person blocked the other (identity module).
type BlockChecker interface {
	BlockState(ctx context.Context, a, b uuid.UUID) (aBlockedB, bBlockedA bool, err error)
}

// directPeerBlocked: in a 1:1 chat, is messaging/calling between the two blocked?
func (s *Service) directPeerBlocked(ctx context.Context, convID, me uuid.UUID) error {
	if s.Blocks == nil {
		return nil
	}
	var peer uuid.UUID
	err := s.pool.QueryRow(ctx, `SELECT m.account_id FROM conversation_members m JOIN conversations c ON c.id = m.conversation_id
		WHERE m.conversation_id = $1 AND c.kind = 'direct' AND m.account_id <> $2 LIMIT 1`, convID, me).Scan(&peer)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil // group, channel or message-yourself
	}
	if err != nil {
		return err
	}
	iBlocked, theyBlocked, err := s.Blocks.BlockState(ctx, me, peer)
	if err != nil {
		return err
	}
	if iBlocked {
		return apperr.Forbidden("blocked", "You blocked this person. Unblock them to send messages.")
	}
	if theyBlocked {
		return apperr.Forbidden("blocked", "You can't message this person.")
	}
	return nil
}

// List returns the caller's conversations, most recently active first.
func (s *Service) List(ctx context.Context, p auth.Principal) ([]Conversation, error) {
	return s.load(ctx, p, nil)
}

// Get returns one conversation.
func (s *Service) Get(ctx context.Context, p auth.Principal, id uuid.UUID) (Conversation, error) {
	cs, err := s.load(ctx, p, &id)
	if err != nil {
		return Conversation{}, err
	}
	if len(cs) == 0 {
		return Conversation{}, errNotFound
	}
	return cs[0], nil
}

func (s *Service) load(ctx context.Context, p auth.Principal, only *uuid.UUID) ([]Conversation, error) {
	rows, err := s.pool.Query(ctx, `SELECT c.id, c.kind, c.title, c.avatar_attachment_id, c.post_policy, me.state, me.role, me.joined_seq, me.read_seq,
		c.next_seq - 1, c.next_rev - 1, c.updated_at,
		(SELECT count(*) FROM messages x WHERE x.conversation_id = c.id AND x.seq > GREATEST(me.read_seq, me.joined_seq - 1)
		   AND x.sender_account_id IS DISTINCT FROM me.account_id AND x.deleted_at IS NULL AND x.msg_type = 'user'),
		me.pinned_at, CASE WHEN me.muted_until > now() THEN LEAST(me.muted_until, '9999-12-31'::timestamptz) END, me.marked_unread
		FROM conversation_members me JOIN conversations c ON c.id = me.conversation_id
		WHERE me.account_id = $1 AND me.state IN ('active','requested') AND ($2::uuid IS NULL OR c.id = $2)
		  -- Deleted ("cleared") chats stay hidden until a new message arrives.
		  AND ($2::uuid IS NOT NULL OR NOT (me.cleared AND c.next_seq - 1 < me.joined_seq))
		  AND (c.kind <> 'channel' OR $2::uuid IS NOT NULL) -- channels are listed per community, not in chats
		ORDER BY c.updated_at DESC LIMIT 500`, p.AccountID, only)
	if err != nil {
		return nil, err
	}
	convs, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Conversation, error) {
		var c Conversation
		err := r.Scan(&c.ID, &c.Kind, &c.Title, &c.AvatarAttachmentID, &c.PostPolicy, &c.MyState, &c.MyRole, &c.MyJoinedSeq, &c.MyReadSeq,
			&c.HeadSeq, &c.HeadRev, &c.UpdatedAt, &c.UnreadCount, &c.PinnedAt, &c.MutedUntil, &c.MarkedUnread)
		c.Members = []Member{}
		return c, err
	})
	if err != nil || len(convs) == 0 {
		return convs, err
	}
	ids := make([]uuid.UUID, len(convs))
	idx := make(map[uuid.UUID]int, len(convs))
	for i, c := range convs {
		ids[i] = c.ID
		idx[c.ID] = i
	}

	var myReceipts bool
	_ = s.pool.QueryRow(ctx, `SELECT COALESCE((privacy->>'read_receipts')::boolean, true) FROM accounts WHERE id = $1`, p.AccountID).Scan(&myReceipts)
	mrows, err := s.pool.Query(ctx, `SELECT m.conversation_id, m.account_id, COALESCE(u.display_form, ''), a.display_name, a.avatar, m.role, m.state,
		CASE WHEN m.account_id = $2 OR ($3 AND COALESCE((a.privacy->>'read_receipts')::boolean, true)) THEN m.read_seq ELSE 0 END,
		COALESCE((SELECT max(dc.delivered_seq) FROM device_cursors dc JOIN devices d ON d.id = dc.device_id
		          WHERE dc.conversation_id = m.conversation_id AND d.account_id = m.account_id), 0)
		FROM conversation_members m JOIN accounts a ON a.id = m.account_id
		LEFT JOIN usernames u ON u.account_id = m.account_id AND u.state = 'active'
		WHERE m.conversation_id = ANY($1::uuid[]) AND m.state IN ('active','requested')
		ORDER BY m.joined_at, m.account_id`, ids, p.AccountID, myReceipts)
	if err != nil {
		return nil, err
	}
	for mrows.Next() {
		var cid uuid.UUID
		var m Member
		if err := mrows.Scan(&cid, &m.AccountID, &m.Username, &m.DisplayName, &m.Avatar, &m.Role, &m.State, &m.ReadSeq, &m.DeliveredSeq); err != nil {
			mrows.Close()
			return nil, err
		}
		if m.ReadSeq > m.DeliveredSeq { // having read implies having received
			m.DeliveredSeq = m.ReadSeq
		}
		convs[idx[cid]].Members = append(convs[idx[cid]].Members, m)
	}
	if err := mrows.Err(); err != nil {
		return nil, err
	}

	frows, err := s.pool.Query(ctx, `SELECT m.conversation_id, m.account_id, a.display_name
		FROM conversation_members m JOIN accounts a ON a.id = m.account_id
		WHERE m.conversation_id = ANY($1::uuid[]) AND m.state IN ('left','removed')
		ORDER BY m.account_id`, ids)
	if err != nil {
		return nil, err
	}
	for frows.Next() {
		var cid uuid.UUID
		var f FormerMember
		if err := frows.Scan(&cid, &f.AccountID, &f.DisplayName); err != nil {
			frows.Close()
			return nil, err
		}
		convs[idx[cid]].FormerMembers = append(convs[idx[cid]].FormerMembers, f)
	}
	if err := frows.Err(); err != nil {
		return nil, err
	}

	last, err := fetch(ctx, s.pool, `SELECT DISTINCT ON (m.conversation_id) `+msgCols+
		msgFrom(`m.conversation_id = ANY($2::uuid[])`)+` ORDER BY m.conversation_id, m.seq DESC`, p.AccountID, ids)
	if err != nil {
		return nil, err
	}
	for i := range last {
		m := last[i]
		convs[idx[m.ConversationID]].LastMessage = &m
	}
	return convs, nil
}

// Accept accepts a message request or a group invitation.
func (s *Service) Accept(ctx context.Context, p auth.Principal, id uuid.UUID) (Conversation, error) {
	tag, err := s.pool.Exec(ctx, `UPDATE conversation_members SET state = 'active' WHERE conversation_id = $1 AND account_id = $2 AND state IN ('active','requested')`, id, p.AccountID)
	if err != nil {
		return Conversation{}, err
	}
	if tag.RowsAffected() == 0 {
		return Conversation{}, errNotFound
	}
	c, err := s.Get(ctx, p, id)
	if err == nil {
		s.notifyMembers(c, map[string]any{"type": "conversation.updated", "conversation_id": id})
	}
	return c, err
}

// --- sending ---

// SendInput is a message submission.
type SendInput struct {
	ClientMsgID  uuid.UUID  `json:"client_msg_id"`
	Envelope     string     `json:"envelope"`
	Payload      []byte     `json:"payload"`
	ReplyToSeq   *int64     `json:"reply_to_seq,omitempty"`
	AttachmentID *uuid.UUID `json:"attachment_id,omitempty"`
	ViewOnce     bool       `json:"view_once,omitempty"`
}

// plainContent is the plain-v0 content schema (see apps/mobile/lib/core/models.dart).
type plainContent struct {
	V       int      `json:"v"`
	Type    string   `json:"type"`
	Text    *string  `json:"text"`
	Q       string   `json:"q"`       // poll question
	Options []string `json:"options"` // poll options
	Title   string   `json:"title"`   // event name
}

// parsePlain validates a plain-v0 payload and returns its type and searchable text.
func parsePlain(payload []byte) (typ, text string, err error) {
	var c plainContent
	if json.Unmarshal(payload, &c) != nil || c.V != 1 {
		return "", "", apperr.Invalid("invalid_payload", "Message content is malformed")
	}
	if c.Text != nil {
		text = *c.Text
	}
	switch c.Type {
	case "text":
		if strings.TrimSpace(text) == "" {
			return "", "", apperr.Invalid("empty_message", "Message is empty")
		}
		if utf8.RuneCountInString(text) > maxTextRunes {
			return "", "", apperr.TooLarge("Message is too long")
		}
	case "image", "file", "voice", "video", "sticker", "gif":
		if utf8.RuneCountInString(text) > maxCaptionRunes {
			return "", "", apperr.TooLarge("Caption is too long")
		}
	case "pack", "creation": // a shared Studio pack/creation: text is its name (sent by the studio module)
		if strings.TrimSpace(text) == "" || utf8.RuneCountInString(text) > 64 {
			return "", "", apperr.Invalid("invalid_payload", "Shared item needs a name")
		}
	case "poll": // a question with 2-8 options; votes are separate poll_vote messages
		q := strings.TrimSpace(c.Q)
		if q == "" || utf8.RuneCountInString(q) > 120 || len(c.Options) < 2 || len(c.Options) > 8 {
			return "", "", apperr.Invalid("invalid_payload", "A poll needs a question and 2 to 8 options")
		}
		for _, o := range c.Options {
			if strings.TrimSpace(o) == "" || utf8.RuneCountInString(o) > 60 {
				return "", "", apperr.Invalid("invalid_payload", "Poll options must be 1 to 60 characters")
			}
		}
		text = q
	case "event":
		t := strings.TrimSpace(c.Title)
		if t == "" || utf8.RuneCountInString(t) > 80 {
			return "", "", apperr.Invalid("invalid_payload", "An event needs a name of up to 80 characters")
		}
		text = t
	case "poll_vote", "event_rsvp": // small follow-ups that point at a poll or event message
	default:
		return "", "", apperr.Invalid("unsupported_content", "Unsupported message type")
	}
	return c.Type, text, nil
}

func (s *Service) checkPayload(envelope string, payload []byte) (typ, text string, err error) {
	if envelope != "plain-v0" { // "mls-v1" is accepted once MLS support exists server-side
		return "", "", apperr.Invalid("unsupported_envelope", "Unsupported envelope")
	}
	if len(payload) == 0 {
		return "", "", apperr.Invalid("empty_payload", "payload is required")
	}
	if len(payload) > s.maxPayloadBytes {
		return "", "", apperr.TooLarge("Message payload too large")
	}
	return parsePlain(payload)
}

func nullIfEmpty(s string) *string {
	if strings.TrimSpace(s) == "" {
		return nil
	}
	return &s
}

// Send stores a message exactly once per (sender device, client_msg_id) and assigns the next
// per-conversation seq (ADR-008). A retry returns the original message with created=false.
func (s *Service) Send(ctx context.Context, p auth.Principal, convID uuid.UUID, in SendInput) (Message, bool, error) {
	if in.ClientMsgID == uuid.Nil {
		return Message{}, false, apperr.Invalid("invalid_client_msg_id", "client_msg_id (UUIDv7) is required")
	}
	typ, text, err := s.checkPayload(in.Envelope, in.Payload)
	if err != nil {
		return Message{}, false, err
	}
	if in.ViewOnce && typ != "text" && typ != "image" && typ != "video" && typ != "voice" {
		return Message{}, false, apperr.Invalid("view_once_unsupported", "Only texts, photos, videos and voice notes can be view once")
	}
	if in.ViewOnce && in.ReplyToSeq != nil {
		return Message{}, false, apperr.Invalid("view_once_unsupported", "View-once messages can't be replies")
	}
	if (typ == "text" || typ == "pack" || typ == "creation" || typ == "poll" || typ == "event" || typ == "poll_vote" || typ == "event_rsvp") != (in.AttachmentID == nil) {
		return Message{}, false, apperr.Invalid("attachment_mismatch", "Attachment messages need exactly one attachment; text messages none")
	}

	if err := s.directPeerBlocked(ctx, convID, p.AccountID); err != nil {
		return Message{}, false, err
	}
	var seq int64
	created, accepted := false, false
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		mem, err := requireMember(ctx, tx, convID, p.AccountID, true)
		if err != nil {
			return err
		}
		if mem.PostPolicy == "admins" && !mem.isAdmin() {
			return apperr.Forbidden("announcement_only", "Only admins and moderators can post in this channel")
		}
		var existingConv uuid.UUID
		err = tx.QueryRow(ctx, `SELECT conversation_id, seq FROM messages WHERE sender_device_id = $1 AND client_msg_id = $2`,
			p.DeviceID, in.ClientMsgID).Scan(&existingConv, &seq)
		if err == nil {
			if existingConv != convID {
				return apperr.Conflict("client_msg_id_reused", "client_msg_id already used in another conversation")
			}
			return nil // idempotent retry
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			return err
		}
		if in.ReplyToSeq != nil {
			var mt string
			var deleted, vo bool
			err := tx.QueryRow(ctx, `SELECT msg_type, deleted_at IS NOT NULL, view_once FROM messages WHERE conversation_id = $1 AND seq = $2 AND seq >= $3`,
				convID, *in.ReplyToSeq, mem.JoinedSeq).Scan(&mt, &deleted, &vo)
			if err == nil && vo {
				return apperr.Invalid("invalid_reply", "You can't reply to a view-once message")
			}
			if errors.Is(err, pgx.ErrNoRows) || (err == nil && mt != "user") {
				return apperr.Invalid("invalid_reply", "The message you replied to is not available")
			}
			if err != nil {
				return err
			}
			if deleted {
				return apperr.Invalid("reply_to_deleted", "The message you replied to was deleted")
			}
		}
		if in.AttachmentID != nil {
			var kind string
			var filename *string
			err := tx.QueryRow(ctx, `SELECT kind, filename FROM attachments WHERE id = $1 AND conversation_id = $2 AND uploader_account_id = $3
				AND purpose = 'message' AND message_seq IS NULL AND deleted_at IS NULL FOR UPDATE`,
				*in.AttachmentID, convID, p.AccountID).Scan(&kind, &filename)
			if errors.Is(err, pgx.ErrNoRows) {
				return apperr.Invalid("invalid_attachment", "Attachment not found or already sent")
			}
			if err != nil {
				return err
			}
			if kind != typ && !((typ == "sticker" || typ == "gif") && (kind == "image" || kind == "video")) {
				return apperr.Invalid("attachment_mismatch", "Attachment type does not match the message type")
			}
			if filename != nil {
				text = strings.TrimSpace(text + " " + *filename)
			}
		}
		if mem.State == "requested" { // replying to a request / posting in a group accepts it
			if _, err := tx.Exec(ctx, `UPDATE conversation_members SET state = 'active' WHERE conversation_id = $1 AND account_id = $2`, convID, p.AccountID); err != nil {
				return err
			}
			accepted = true
		}
		var rev int64
		if err := tx.QueryRow(ctx, `UPDATE conversations SET next_seq = next_seq + 1, next_rev = next_rev + 1, updated_at = now()
			WHERE id = $1 RETURNING next_seq - 1, next_rev - 1`, convID).Scan(&seq, &rev); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO messages (conversation_id, seq, rev, sender_account_id, sender_device_id, client_msg_id, envelope, payload, size_bytes,
			reply_to_seq, attachment_id, search_text, view_once) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)`,
			convID, seq, rev, p.AccountID, p.DeviceID, in.ClientMsgID, in.Envelope, in.Payload, len(in.Payload),
			in.ReplyToSeq, in.AttachmentID, viewOnceSearch(in.ViewOnce, text), in.ViewOnce); err != nil {
			return err
		}
		if in.AttachmentID != nil {
			if _, err := tx.Exec(ctx, `UPDATE attachments SET message_seq = $2 WHERE id = $1`, *in.AttachmentID, seq); err != nil {
				return err
			}
		}
		created = true
		// The sending device already has the message, and the sender has read it.
		if _, err := tx.Exec(ctx, `UPDATE conversation_members SET read_seq = GREATEST(read_seq, $3) WHERE conversation_id = $1 AND account_id = $2`,
			convID, p.AccountID, seq); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `INSERT INTO device_cursors (device_id, conversation_id, delivered_seq) VALUES ($1, $2, $3)
			ON CONFLICT (device_id, conversation_id) DO UPDATE SET delivered_seq = GREATEST(device_cursors.delivered_seq, EXCLUDED.delivered_seq), updated_at = now()`,
			p.DeviceID, convID, seq)
		return err
	})
	if db.IsUniqueViolation(err, "messages_sender_device_id_client_msg_id_key") {
		return s.Send(ctx, p, convID, in) // lost a race with a concurrent retry; now dedups
	}
	if err != nil {
		return Message{}, false, err
	}
	msg, err := fetchOne(ctx, s.pool, p.AccountID, convID, seq)
	if err != nil {
		return Message{}, false, err
	}
	if created {
		s.broadcastMessage(ctx, "message.new", msg)
		if accepted {
			ids, _ := s.memberAccounts(ctx, convID)
			s.notify.Notify(ids, map[string]any{"type": "conversation.updated", "conversation_id": convID})
		}
	}
	return msg, created, nil
}

// MessagesQuery selects a page of messages.
type MessagesQuery struct {
	AfterSeq, BeforeSeq int64
	ChangedAfterRev     int64 // >= 0 selects "everything that changed since rev" (catch-up)
	Limit               int
}

// Messages returns a page of messages. ChangedAfterRev pages by rev (new, edited, deleted
// and re-reacted messages); BeforeSeq pages backwards (history); otherwise forward by seq.
func (s *Service) Messages(ctx context.Context, p auth.Principal, convID uuid.UUID, q MessagesQuery) ([]Message, error) {
	if q.Limit <= 0 || q.Limit > 500 {
		q.Limit = 100
	}
	if _, err := requireMember(ctx, s.pool, convID, p.AccountID, false); err != nil {
		return nil, err
	}
	switch {
	case q.ChangedAfterRev >= 0:
		return fetch(ctx, s.pool, `SELECT `+msgCols+msgFrom(`m.conversation_id = $2 AND m.rev > $3`)+` ORDER BY m.rev LIMIT $4`,
			p.AccountID, convID, q.ChangedAfterRev, q.Limit)
	case q.BeforeSeq > 0:
		return fetch(ctx, s.pool, `SELECT * FROM (SELECT `+msgCols+msgFrom(`m.conversation_id = $2 AND m.seq < $3`)+
			` ORDER BY m.seq DESC LIMIT $4) t ORDER BY seq`, p.AccountID, convID, q.BeforeSeq, q.Limit)
	default:
		return fetch(ctx, s.pool, `SELECT `+msgCols+msgFrom(`m.conversation_id = $2 AND m.seq > $3`)+` ORDER BY m.seq LIMIT $4`,
			p.AccountID, convID, q.AfterSeq, q.Limit)
	}
}

// Message returns one message (e.g. the original of a reply).
func (s *Service) Message(ctx context.Context, p auth.Principal, convID uuid.UUID, seq int64) (Message, error) {
	if _, err := requireMember(ctx, s.pool, convID, p.AccountID, false); err != nil {
		return Message{}, err
	}
	return fetchOne(ctx, s.pool, p.AccountID, convID, seq)
}

// --- receipts ---

// Ack records that the caller's device has stored messages up to upToSeq (delivery receipt).
// Delivery is never treated as having been read; see MarkRead.
func (s *Service) Ack(ctx context.Context, p auth.Principal, convID uuid.UUID, upToSeq int64) (int64, error) {
	var delivered, accountMax int64
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := requireMember(ctx, tx, convID, p.AccountID, false); err != nil {
			return err
		}
		if err := tx.QueryRow(ctx, `INSERT INTO device_cursors (device_id, conversation_id, delivered_seq)
			SELECT $1, c.id, LEAST($3, c.next_seq - 1) FROM conversations c WHERE c.id = $2
			ON CONFLICT (device_id, conversation_id) DO UPDATE SET delivered_seq = GREATEST(device_cursors.delivered_seq, EXCLUDED.delivered_seq), updated_at = now()
			RETURNING delivered_seq`, p.DeviceID, convID, max(upToSeq, 0)).Scan(&delivered); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `SELECT COALESCE(max(dc.delivered_seq), 0) FROM device_cursors dc JOIN devices d ON d.id = dc.device_id
			WHERE dc.conversation_id = $1 AND d.account_id = $2`, convID, p.AccountID).Scan(&accountMax)
	})
	if err != nil {
		return 0, err
	}
	ids, _ := s.memberAccounts(ctx, convID)
	s.notify.Notify(ids, map[string]any{"type": "delivery.update", "conversation_id": convID, "account_id": p.AccountID, "delivered_seq": accountMax})
	return delivered, nil
}

// MarkRead records that the person has seen messages up to upToSeq. Clients call it only
// while the conversation is on screen. Pending message requests / invitations never emit
// read receipts, so the sender cannot tell the request was seen (FR-ID-13).
func (s *Service) MarkRead(ctx context.Context, p auth.Principal, convID uuid.UUID, upToSeq int64) (int64, error) {
	var readSeq int64
	changed := false
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		mem, err := requireMember(ctx, tx, convID, p.AccountID, true)
		if err != nil {
			return err
		}
		if mem.State != "active" {
			return tx.QueryRow(ctx, `SELECT read_seq FROM conversation_members WHERE conversation_id = $1 AND account_id = $2`, convID, p.AccountID).Scan(&readSeq)
		}
		var before int64
		if err := tx.QueryRow(ctx, `SELECT read_seq FROM conversation_members WHERE conversation_id = $1 AND account_id = $2`, convID, p.AccountID).Scan(&before); err != nil {
			return err
		}
		if err := tx.QueryRow(ctx, `UPDATE conversation_members me SET read_seq = GREATEST(me.read_seq, LEAST($3, c.next_seq - 1)), marked_unread = false
			FROM conversations c WHERE c.id = me.conversation_id AND me.conversation_id = $1 AND me.account_id = $2 RETURNING me.read_seq`,
			convID, p.AccountID, max(upToSeq, 0)).Scan(&readSeq); err != nil {
			return err
		}
		changed = readSeq > before
		// Reading on this device also means this device has the messages.
		_, err = tx.Exec(ctx, `INSERT INTO device_cursors (device_id, conversation_id, delivered_seq) VALUES ($1, $2, $3)
			ON CONFLICT (device_id, conversation_id) DO UPDATE SET delivered_seq = GREATEST(device_cursors.delivered_seq, EXCLUDED.delivered_seq), updated_at = now()`,
			p.DeviceID, convID, readSeq)
		return err
	})
	if err != nil {
		return 0, err
	}
	if changed {
		// Read receipts are reciprocal and off when either side disabled them (privacy setting);
		// the reader's own devices always sync.
		rows, err := s.pool.Query(ctx, `SELECT m.account_id FROM conversation_members m JOIN accounts a ON a.id = m.account_id
			WHERE m.conversation_id = $1 AND m.state IN ('active','requested') AND (m.account_id = $2 OR (
				COALESCE((a.privacy->>'read_receipts')::boolean, true) AND
				COALESCE((SELECT (privacy->>'read_receipts')::boolean FROM accounts WHERE id = $2), true)))`, convID, p.AccountID)
		if err == nil {
			ids, _ := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
			s.notify.Notify(ids, map[string]any{"type": "read.update", "conversation_id": convID, "account_id": p.AccountID, "read_seq": readSeq})
		}
	}
	return readSeq, nil
}

// --- notification helpers ---

func (s *Service) memberAccounts(ctx context.Context, convID uuid.UUID) ([]uuid.UUID, error) {
	rows, err := s.pool.Query(ctx, `SELECT account_id FROM conversation_members WHERE conversation_id = $1 AND state IN ('active','requested')`, convID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

// broadcastMessage sends a message event to every member allowed to see it: members who
// joined after the message get nothing, and members who joined after a replied-to original
// get the reply preview redacted.
func (s *Service) broadcastMessage(ctx context.Context, typ string, msg Message) {
	rows, err := s.pool.Query(ctx, `SELECT account_id, joined_seq FROM conversation_members WHERE conversation_id = $1 AND state IN ('active','requested')`, msg.ConversationID)
	if err != nil {
		return
	}
	var full, redacted []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		var joined int64
		if rows.Scan(&id, &joined) != nil {
			continue
		}
		switch {
		case joined > msg.Seq:
		case msg.ReplyTo != nil && !msg.ReplyTo.Unavailable && joined > msg.ReplyTo.Seq:
			redacted = append(redacted, id)
		default:
			full = append(full, id)
		}
	}
	rows.Close()
	if len(full) > 0 {
		s.notify.Notify(full, map[string]any{"type": typ, "conversation_id": msg.ConversationID, "message": msg})
	}
	if len(redacted) > 0 {
		m := msg
		m.ReplyTo = &ReplyRef{Seq: msg.ReplyTo.Seq, Unavailable: true}
		s.notify.Notify(redacted, map[string]any{"type": typ, "conversation_id": msg.ConversationID, "message": m})
	}
}

func (s *Service) notifyMembers(c Conversation, event any) {
	ids := make([]uuid.UUID, 0, len(c.Members))
	for _, m := range c.Members {
		ids = append(ids, m.AccountID)
	}
	s.notify.Notify(ids, event)
}

// TypingAudience returns the other active members to notify when accountID types in convID.
// It errors if the caller is not an active member.
func (s *Service) TypingAudience(ctx context.Context, accountID, convID uuid.UUID) ([]uuid.UUID, error) {
	if _, err := requireActive(ctx, s.pool, convID, accountID, false); err != nil {
		return nil, err
	}
	rows, err := s.pool.Query(ctx, `SELECT account_id FROM conversation_members WHERE conversation_id = $1 AND state = 'active' AND account_id <> $2`, convID, accountID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

// Connections returns the accounts with which accountID has an accepted one-to-one chat
// (both sides active). These are the user's "contacts" for status audiences (OD-21, ADR-016).
func (s *Service) Connections(ctx context.Context, accountID uuid.UUID) ([]uuid.UUID, error) {
	rows, err := s.pool.Query(ctx, `SELECT other.account_id FROM conversation_members me
		JOIN conversations c ON c.id = me.conversation_id AND c.kind = 'direct'
		JOIN conversation_members other ON other.conversation_id = c.id AND other.account_id <> me.account_id
		WHERE me.account_id = $1 AND me.state = 'active' AND other.state = 'active'`, accountID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

func viewOnceSearch(viewOnce bool, text string) *string {
	if viewOnce {
		return nil // never searchable
	}
	return nullIfEmpty(text)
}
