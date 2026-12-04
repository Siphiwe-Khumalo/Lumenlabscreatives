// Package conversations owns conversations, membership, messages and delivery cursors.
//
// Message payloads are opaque bytes: this package never parses, inspects or logs them.
// Until MLS lands (ADR-004) clients send envelope "plain-v0", which is NOT end-to-end
// encrypted — see docs/ARCHITECTURAL_DECISIONS.md ADR-021.
package conversations

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
	"pingo/server/internal/identity"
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
	pool            *pgxpool.Pool
	users           UserLookup
	notify          Notifier
	maxPayloadBytes int
}

// NewService constructs the service.
func NewService(pool *pgxpool.Pool, users UserLookup, n Notifier, maxPayloadBytes int) *Service {
	return &Service{pool: pool, users: users, notify: n, maxPayloadBytes: maxPayloadBytes}
}

// Member is a conversation participant as seen by other members.
type Member struct {
	AccountID    uuid.UUID `json:"account_id"`
	Username     string    `json:"username"`
	DisplayName  string    `json:"display_name"`
	Role         string    `json:"role"`
	State        string    `json:"state"`
	DeliveredSeq int64     `json:"delivered_seq"` // highest seq stored by any of the member's devices
}

// Message is a stored message. Payload is opaque (base64 in JSON).
type Message struct {
	ConversationID uuid.UUID `json:"conversation_id"`
	Seq            int64     `json:"seq"`
	ClientMsgID    uuid.UUID `json:"client_msg_id"`
	SenderID       uuid.UUID `json:"sender_id"`
	Envelope       string    `json:"envelope"`
	Payload        []byte    `json:"payload"`
	CreatedAt      time.Time `json:"created_at"`
}

// Conversation is the caller's view of a conversation.
type Conversation struct {
	ID          uuid.UUID `json:"id"`
	Kind        string    `json:"kind"`
	MyState     string    `json:"my_state"` // "active" or "requested" (message request awaiting acceptance)
	HeadSeq     int64     `json:"head_seq"`
	UpdatedAt   time.Time `json:"updated_at"`
	Members     []Member  `json:"members"`
	LastMessage *Message  `json:"last_message,omitempty"`
}

var errNotFound = apperr.NotFound("Conversation not found")

// requireMember returns the caller's membership state, locking the row when forUpdate.
// Non-members get 404 so conversation existence is not leaked.
func requireMember(ctx context.Context, q pgx.Tx, convID, accountID uuid.UUID, forUpdate bool) (string, error) {
	sql := `SELECT state FROM conversation_members WHERE conversation_id = $1 AND account_id = $2 AND state IN ('active','requested')`
	if forUpdate {
		sql += ` FOR UPDATE`
	}
	var state string
	err := q.QueryRow(ctx, sql, convID, accountID).Scan(&state)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", errNotFound
	}
	return state, err
}

// CreateDirect returns the 1:1 conversation with username, creating it if needed.
// The other person sees it as a message request until they accept or reply (FR-ID-13).
func (s *Service) CreateDirect(ctx context.Context, p auth.Principal, username string) (Conversation, error) {
	target, err := s.users.UserByUsername(ctx, username)
	if err != nil {
		return Conversation{}, err
	}
	if target.ID == p.AccountID {
		return Conversation{}, apperr.Invalid("invalid_participant", "You cannot start a conversation with yourself")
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
	rows, err := s.pool.Query(ctx, `SELECT c.id, c.kind, me.state, c.next_seq - 1, c.updated_at
		FROM conversation_members me JOIN conversations c ON c.id = me.conversation_id
		WHERE me.account_id = $1 AND me.state IN ('active','requested') AND ($2::uuid IS NULL OR c.id = $2)
		ORDER BY c.updated_at DESC LIMIT 500`, p.AccountID, only)
	if err != nil {
		return nil, err
	}
	convs, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Conversation, error) {
		var c Conversation
		err := r.Scan(&c.ID, &c.Kind, &c.MyState, &c.HeadSeq, &c.UpdatedAt)
		c.Members = []Member{}
		return c, err
	})
	if err != nil || len(convs) == 0 {
		return convs, err
	}
	ids := make([]string, len(convs))
	idx := make(map[uuid.UUID]int, len(convs))
	for i, c := range convs {
		ids[i] = c.ID.String()
		idx[c.ID] = i
	}

	mrows, err := s.pool.Query(ctx, `SELECT m.conversation_id, m.account_id, COALESCE(u.display_form, ''), a.display_name, m.role, m.state,
		COALESCE((SELECT max(dc.delivered_seq) FROM device_cursors dc JOIN devices d ON d.id = dc.device_id
		          WHERE dc.conversation_id = m.conversation_id AND d.account_id = m.account_id), 0)
		FROM conversation_members m JOIN accounts a ON a.id = m.account_id
		LEFT JOIN usernames u ON u.account_id = m.account_id AND u.state = 'active'
		WHERE m.conversation_id = ANY($1::uuid[]) AND m.state IN ('active','requested')
		ORDER BY m.joined_at`, ids)
	if err != nil {
		return nil, err
	}
	for mrows.Next() {
		var cid uuid.UUID
		var m Member
		if err := mrows.Scan(&cid, &m.AccountID, &m.Username, &m.DisplayName, &m.Role, &m.State, &m.DeliveredSeq); err != nil {
			mrows.Close()
			return nil, err
		}
		convs[idx[cid]].Members = append(convs[idx[cid]].Members, m)
	}
	if err := mrows.Err(); err != nil {
		return nil, err
	}

	lrows, err := s.pool.Query(ctx, `SELECT DISTINCT ON (conversation_id) conversation_id, seq, client_msg_id, sender_account_id, envelope, payload, created_at
		FROM messages WHERE conversation_id = ANY($1::uuid[]) ORDER BY conversation_id, seq DESC`, ids)
	if err != nil {
		return nil, err
	}
	last, err := pgx.CollectRows(lrows, scanMessage)
	if err != nil {
		return nil, err
	}
	for i := range last {
		m := last[i]
		convs[idx[m.ConversationID]].LastMessage = &m
	}
	return convs, nil
}

func scanMessage(r pgx.CollectableRow) (Message, error) {
	var m Message
	var sender *uuid.UUID
	err := r.Scan(&m.ConversationID, &m.Seq, &m.ClientMsgID, &sender, &m.Envelope, &m.Payload, &m.CreatedAt)
	if sender != nil {
		m.SenderID = *sender
	}
	return m, err
}

// Accept accepts a message request.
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

// SendInput is a message submission.
type SendInput struct {
	ClientMsgID uuid.UUID `json:"client_msg_id"`
	Envelope    string    `json:"envelope"`
	Payload     []byte    `json:"payload"`
}

// Send stores a message exactly once per (sender device, client_msg_id) and assigns the next
// per-conversation seq (ADR-008). A retry returns the original message with created=false.
func (s *Service) Send(ctx context.Context, p auth.Principal, convID uuid.UUID, in SendInput) (Message, bool, error) {
	if in.ClientMsgID == uuid.Nil {
		return Message{}, false, apperr.Invalid("invalid_client_msg_id", "client_msg_id (UUIDv7) is required")
	}
	if in.Envelope != "plain-v0" { // "mls-v1" is accepted once MLS support exists server-side
		return Message{}, false, apperr.Invalid("unsupported_envelope", "Unsupported envelope")
	}
	if len(in.Payload) == 0 {
		return Message{}, false, apperr.Invalid("empty_payload", "payload is required")
	}
	if len(in.Payload) > s.maxPayloadBytes {
		return Message{}, false, apperr.TooLarge("Message payload too large")
	}

	var msg Message
	created, accepted := false, false
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		state, err := requireMember(ctx, tx, convID, p.AccountID, true)
		if err != nil {
			return err
		}
		erows, err := tx.Query(ctx, `SELECT conversation_id, seq, client_msg_id, sender_account_id, envelope, payload, created_at
			FROM messages WHERE sender_device_id = $1 AND client_msg_id = $2`, p.DeviceID, in.ClientMsgID)
		if err != nil {
			return err
		}
		existing, err := pgx.CollectRows(erows, scanMessage)
		if err != nil {
			return err
		}
		if len(existing) == 1 {
			if existing[0].ConversationID != convID {
				return apperr.Conflict("client_msg_id_reused", "client_msg_id already used in another conversation")
			}
			msg = existing[0]
			return nil
		}
		if state == "requested" { // replying to a message request accepts it
			if _, err := tx.Exec(ctx, `UPDATE conversation_members SET state = 'active' WHERE conversation_id = $1 AND account_id = $2`, convID, p.AccountID); err != nil {
				return err
			}
			accepted = true
		}
		var seq int64
		if err := tx.QueryRow(ctx, `UPDATE conversations SET next_seq = next_seq + 1, updated_at = now() WHERE id = $1 RETURNING next_seq - 1`, convID).Scan(&seq); err != nil {
			return err
		}
		msg = Message{ConversationID: convID, Seq: seq, ClientMsgID: in.ClientMsgID, SenderID: p.AccountID, Envelope: in.Envelope, Payload: in.Payload}
		if err := tx.QueryRow(ctx, `INSERT INTO messages (conversation_id, seq, sender_account_id, sender_device_id, client_msg_id, envelope, payload, size_bytes)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING created_at`,
			convID, seq, p.AccountID, p.DeviceID, in.ClientMsgID, in.Envelope, in.Payload, len(in.Payload)).Scan(&msg.CreatedAt); err != nil {
			return err
		}
		created = true
		// The sending device already has the message.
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
	if created {
		ids, _ := s.memberAccounts(ctx, convID)
		s.notify.Notify(ids, map[string]any{"type": "message.new", "conversation_id": convID, "message": msg})
		if accepted {
			s.notify.Notify(ids, map[string]any{"type": "conversation.updated", "conversation_id": convID})
		}
	}
	return msg, created, nil
}

// Messages returns a page of messages in seq order. With afterSeq it pages forward
// (sync/catch-up); with beforeSeq it pages backwards (history scroll).
func (s *Service) Messages(ctx context.Context, p auth.Principal, convID uuid.UUID, afterSeq, beforeSeq int64, limit int) ([]Message, error) {
	if limit <= 0 || limit > 500 {
		limit = 100
	}
	var out []Message
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := requireMember(ctx, tx, convID, p.AccountID, false); err != nil {
			return err
		}
		var rows pgx.Rows
		var err error
		if beforeSeq > 0 {
			rows, err = tx.Query(ctx, `SELECT * FROM (SELECT conversation_id, seq, client_msg_id, sender_account_id, envelope, payload, created_at
				FROM messages WHERE conversation_id = $1 AND seq < $2 ORDER BY seq DESC LIMIT $3) t ORDER BY seq`, convID, beforeSeq, limit)
		} else {
			rows, err = tx.Query(ctx, `SELECT conversation_id, seq, client_msg_id, sender_account_id, envelope, payload, created_at
				FROM messages WHERE conversation_id = $1 AND seq > $2 ORDER BY seq LIMIT $3`, convID, afterSeq, limit)
		}
		if err != nil {
			return err
		}
		out, err = pgx.CollectRows(rows, scanMessage)
		return err
	})
	if out == nil {
		out = []Message{}
	}
	return out, err
}

// Ack records that the caller's device has stored messages up to upToSeq (delivery receipt).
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

func (s *Service) memberAccounts(ctx context.Context, convID uuid.UUID) ([]uuid.UUID, error) {
	rows, err := s.pool.Query(ctx, `SELECT account_id FROM conversation_members WHERE conversation_id = $1 AND state IN ('active','requested')`, convID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

func (s *Service) notifyMembers(c Conversation, event any) {
	ids := make([]uuid.UUID, 0, len(c.Members))
	for _, m := range c.Members {
		ids = append(ids, m.AccountID)
	}
	s.notify.Notify(ids, event)
}
