// Package calls implements voice/video call signalling over the realtime hub. Media flows
// over WebRTC (DTLS-SRTP), peer-to-peer or through a TURN relay; the server never sees it.
// 1:1 calls and small group calls (mesh: each phone connects to every other phone, up to
// MaxGroupCall people); in group calls signals are addressed to one participant ("to").
package calls

import (
	"context"
	"crypto/hmac"
	"crypto/sha1"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
)

const (
	RingTimeout  = 45 * time.Second
	MaxGroupCall = 8
	maxSignalLen = 64 << 10
	turnTTL      = 12 * time.Hour
)

type Conversations interface {
	CallPeers(ctx context.Context, convID, account uuid.UUID) (peers []uuid.UUID, group bool, err error)
	RecordCall(ctx context.Context, p auth.Principal, convID uuid.UUID, fields map[string]any)
}

// FeatureFlags is the remote kill switch (appconfig); nil = everything on.
type FeatureFlags interface {
	FeatureGuard(ctx context.Context, account uuid.UUID, key string) error
}

type Notifier interface {
	Notify(accountIDs []uuid.UUID, event any)
}

// ICEConfig is the STUN/TURN setup handed to clients.
type ICEConfig struct {
	STUN       []string
	TURN       []string
	TURNSecret string // coturn "use-auth-secret" shared secret: short-lived HMAC credentials
}

type Service struct {
	Flags  FeatureFlags
	pool   *pgxpool.Pool
	convs  Conversations
	hub    Notifier
	ice    ICEConfig
	now    func() time.Time
	mu     sync.Mutex
	timers map[uuid.UUID]*time.Timer
	// RingTimeout can be shortened in tests.
	RingTimeout time.Duration
}

func NewService(pool *pgxpool.Pool, c Conversations, hub Notifier, ice ICEConfig) *Service {
	return &Service{pool: pool, convs: c, hub: hub, ice: ice, now: time.Now, timers: map[uuid.UUID]*time.Timer{}, RingTimeout: RingTimeout}
}

var errNF = apperr.NotFound("Call not found")

type Participant struct {
	AccountID uuid.UUID  `json:"account_id"`
	DeviceID  *uuid.UUID `json:"device_id,omitempty"`
	State     string     `json:"state"`
}

type Call struct {
	ID             uuid.UUID     `json:"id"`
	ConversationID uuid.UUID     `json:"conversation_id"`
	CallerID       uuid.UUID     `json:"caller_id"`
	CallerDevice   uuid.UUID     `json:"caller_device"`
	Video          bool          `json:"video"`
	Group          bool          `json:"group"`
	CallerLeft     bool          `json:"caller_left"`
	State          string        `json:"state"`
	Outcome        *string       `json:"outcome,omitempty"`
	CreatedAt      time.Time     `json:"created_at"`
	AnsweredAt     *time.Time    `json:"answered_at,omitempty"`
	EndedAt        *time.Time    `json:"ended_at,omitempty"`
	Participants   []Participant `json:"participants"`
}

type ICEServer struct {
	URLs       []string `json:"urls"`
	Username   string   `json:"username,omitempty"`
	Credential string   `json:"credential,omitempty"`
}

// ICEServers returns STUN servers and, when configured, TURN with time-limited credentials.
func (s *Service) ICEServers(p auth.Principal) []ICEServer {
	out := []ICEServer{}
	if len(s.ice.STUN) > 0 {
		out = append(out, ICEServer{URLs: s.ice.STUN})
	}
	if len(s.ice.TURN) > 0 && s.ice.TURNSecret != "" {
		user := fmt.Sprintf("%d:%s", s.now().Add(turnTTL).Unix(), p.AccountID)
		m := hmac.New(sha1.New, []byte(s.ice.TURNSecret))
		m.Write([]byte(user))
		out = append(out, ICEServer{URLs: s.ice.TURN, Username: user, Credential: base64.StdEncoding.EncodeToString(m.Sum(nil))})
	}
	return out
}

func (s *Service) load(ctx context.Context, id uuid.UUID) (Call, error) {
	var c Call
	err := s.pool.QueryRow(ctx, `SELECT id, conversation_id, caller_id, caller_device, video, is_group, caller_left_at IS NOT NULL, state, outcome, created_at, answered_at, ended_at
		FROM calls WHERE id = $1`, id).Scan(&c.ID, &c.ConversationID, &c.CallerID, &c.CallerDevice, &c.Video, &c.Group, &c.CallerLeft, &c.State, &c.Outcome, &c.CreatedAt, &c.AnsweredAt, &c.EndedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return c, errNF
	}
	if err != nil {
		return c, err
	}
	rows, err := s.pool.Query(ctx, `SELECT account_id, device_id, state FROM call_participants WHERE call_id = $1 ORDER BY account_id`, id)
	if err != nil {
		return c, err
	}
	c.Participants, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (Participant, error) {
		var p Participant
		return p, r.Scan(&p.AccountID, &p.DeviceID, &p.State)
	})
	return c, err
}

func (c Call) accounts() []uuid.UUID {
	ids := []uuid.UUID{c.CallerID}
	for _, p := range c.Participants {
		ids = append(ids, p.AccountID)
	}
	return ids
}

func (c Call) participant(account uuid.UUID) *Participant {
	for i := range c.Participants {
		if c.Participants[i].AccountID == account {
			return &c.Participants[i]
		}
	}
	return nil
}

// present: who is in the call right now (the caller unless they left, plus joined participants).
func (c Call) present() []uuid.UUID {
	var ids []uuid.UUID
	if !c.CallerLeft {
		ids = append(ids, c.CallerID)
	}
	for _, p := range c.Participants {
		if p.State == "joined" {
			ids = append(ids, p.AccountID)
		}
	}
	return ids
}

// inCall reports whether this device is in the call.
func (c Call) inCall(p auth.Principal) bool {
	if p.AccountID == c.CallerID {
		return !c.CallerLeft && p.DeviceID == c.CallerDevice
	}
	me := c.participant(p.AccountID)
	return me != nil && me.State == "joined" && me.DeviceID != nil && *me.DeviceID == p.DeviceID
}

// member: the caller or an invited participant. Everyone else gets "not found".
func (s *Service) get(ctx context.Context, p auth.Principal, id uuid.UUID) (Call, error) {
	c, err := s.load(ctx, id)
	if err != nil {
		return c, err
	}
	if c.CallerID != p.AccountID && c.participant(p.AccountID) == nil {
		return Call{}, errNF
	}
	return c, nil
}

func (s *Service) busy(ctx context.Context, account uuid.UUID) (bool, error) {
	var b bool
	err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM calls c WHERE c.state <> 'ended' AND ((c.caller_id = $1 AND c.caller_left_at IS NULL) OR EXISTS (
		SELECT 1 FROM call_participants p WHERE p.call_id = c.id AND p.account_id = $1 AND p.state = 'joined')))`, account).Scan(&b)
	return b, err
}

// Start rings the other member of a 1:1 conversation. Only an explicit request from the
// caller's device starts a call; the callee must accept before any media is exchanged.
func (s *Service) Start(ctx context.Context, p auth.Principal, convID uuid.UUID, video bool) (Call, error) {
	if s.Flags != nil {
		if err := s.Flags.FeatureGuard(ctx, p.AccountID, "calls"); err != nil {
			return Call{}, err
		}
	}
	peers, group, err := s.convs.CallPeers(ctx, convID, p.AccountID)
	if err != nil {
		return Call{}, err
	}
	if group {
		// A group call already going on in this chat: return it so the app joins it.
		var live uuid.UUID
		err := s.pool.QueryRow(ctx, `SELECT id FROM calls WHERE conversation_id = $1 AND state <> 'ended' ORDER BY created_at DESC LIMIT 1`, convID).Scan(&live)
		if err == nil {
			return s.load(ctx, live)
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			return Call{}, err
		}
	}
	if b, err := s.busy(ctx, p.AccountID); err != nil || b {
		if err == nil {
			err = apperr.Conflict("already_in_call", "You're already in a call")
		}
		return Call{}, err
	}
	id := uuid.Must(uuid.NewV7())
	calleeBusy := false
	for _, peer := range peers {
		if group {
			break // in groups a busy member simply doesn't join
		}
		b, err := s.busy(ctx, peer)
		if err != nil {
			return Call{}, err
		}
		calleeBusy = calleeBusy || b
	}
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return Call{}, err
	}
	defer tx.Rollback(ctx)
	state, outcome := "ringing", (*string)(nil)
	if calleeBusy {
		b := "busy"
		state, outcome = "ended", &b
	}
	if _, err := tx.Exec(ctx, `INSERT INTO calls (id, conversation_id, caller_id, caller_device, video, is_group, state, outcome, ended_at)
		VALUES ($1, $2, $3, $4, $5, $8, $6, $7, CASE WHEN $6 = 'ended' THEN now() END)`, id, convID, p.AccountID, p.DeviceID, video, state, outcome, group); err != nil {
		return Call{}, err
	}
	for _, peer := range peers {
		if _, err := tx.Exec(ctx, `INSERT INTO call_participants (call_id, account_id, state) VALUES ($1, $2, 'invited')`, id, peer); err != nil {
			return Call{}, err
		}
	}
	if err := tx.Commit(ctx); err != nil {
		return Call{}, err
	}
	c, err := s.load(ctx, id)
	if err != nil {
		return c, err
	}
	if calleeBusy {
		s.convs.RecordCall(ctx, p, convID, map[string]any{"call_id": id, "video": video, "outcome": "busy"})
		return c, nil
	}
	s.hub.Notify(peers, map[string]any{"type": "call.incoming", "call": c})
	s.armTimeout(p, c)
	return c, nil
}

func (s *Service) armTimeout(p auth.Principal, c Call) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.timers[c.ID] = time.AfterFunc(s.RingTimeout, func() {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		s.finish(ctx, p, c.ID, "missed", "ringing")
	})
}

func (s *Service) stopTimer(id uuid.UUID) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if t := s.timers[id]; t != nil {
		t.Stop()
		delete(s.timers, id)
	}
}

// Accept joins the call from this device (other devices of the account stop ringing).
func (s *Service) Accept(ctx context.Context, p auth.Principal, id uuid.UUID) (Call, error) {
	c, err := s.get(ctx, p, id)
	if err != nil {
		return c, err
	}
	if c.Group {
		return s.join(ctx, p, c)
	}
	me := c.participant(p.AccountID)
	if me == nil {
		return c, apperr.Forbidden("not_invited", "Only the person being called can answer")
	}
	if c.State != "ringing" || me.State != "invited" {
		return c, apperr.Conflict("call_not_ringing", "This call is no longer ringing")
	}
	tag, err := s.pool.Exec(ctx, `UPDATE call_participants SET state = 'joined', device_id = $3, joined_at = now()
		WHERE call_id = $1 AND account_id = $2 AND state = 'invited'`, id, p.AccountID, p.DeviceID)
	if err != nil || tag.RowsAffected() == 0 {
		return c, apperr.Conflict("call_not_ringing", "This call is no longer ringing")
	}
	if _, err := s.pool.Exec(ctx, `UPDATE calls SET state = 'active', answered_at = now() WHERE id = $1 AND state = 'ringing'`, id); err != nil {
		return c, err
	}
	s.stopTimer(id)
	c, err = s.load(ctx, id)
	if err == nil {
		s.hub.Notify(c.accounts(), map[string]any{"type": "call.update", "call": c})
	}
	return c, err
}

// join: answer, join late or rejoin a group call from this device.
func (s *Service) join(ctx context.Context, p auth.Principal, c Call) (Call, error) {
	if c.State == "ended" {
		return c, apperr.Conflict("call_ended", "This call has ended")
	}
	if c.inCall(p) {
		return c, nil
	}
	if b, err := s.busy(ctx, p.AccountID); err != nil || b {
		if err == nil && !(p.AccountID == c.CallerID && !c.CallerLeft) {
			err = apperr.Conflict("already_in_call", "You're already in a call")
		}
		if err != nil {
			return c, err
		}
	}
	if len(c.present()) >= MaxGroupCall {
		return c, apperr.Conflict("call_full", fmt.Sprintf("This call is full (%d people max)", MaxGroupCall))
	}
	if p.AccountID == c.CallerID {
		if _, err := s.pool.Exec(ctx, `UPDATE calls SET caller_left_at = NULL, caller_device = $2 WHERE id = $1`, c.ID, p.DeviceID); err != nil {
			return c, err
		}
	} else {
		if c.participant(p.AccountID) == nil {
			return Call{}, errNF
		}
		if _, err := s.pool.Exec(ctx, `UPDATE call_participants SET state = 'joined', device_id = $3, joined_at = now(), left_at = NULL
			WHERE call_id = $1 AND account_id = $2`, c.ID, p.AccountID, p.DeviceID); err != nil {
			return c, err
		}
		if c.State == "ringing" {
			if _, err := s.pool.Exec(ctx, `UPDATE calls SET state = 'active', answered_at = now() WHERE id = $1 AND state = 'ringing'`, c.ID); err != nil {
				return c, err
			}
			s.stopTimer(c.ID)
		}
	}
	c, err := s.load(ctx, c.ID)
	if err == nil {
		s.hub.Notify(c.accounts(), map[string]any{"type": "call.update", "call": c})
	}
	return c, err
}

// groupHangup: in a group call one person leaving doesn't end it for everyone.
func (s *Service) groupHangup(ctx context.Context, p auth.Principal, c Call, reason string) (Call, error) {
	isCaller := p.AccountID == c.CallerID
	if c.State == "ringing" {
		if isCaller {
			return s.finish(ctx, p, c.ID, "cancelled", c.State)
		}
		if _, err := s.pool.Exec(ctx, `UPDATE call_participants SET state = 'declined' WHERE call_id = $1 AND account_id = $2 AND state = 'invited'`, c.ID, p.AccountID); err != nil {
			return c, err
		}
		var waiting bool
		if err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM call_participants WHERE call_id = $1 AND state = 'invited')`, c.ID).Scan(&waiting); err != nil {
			return c, err
		}
		if !waiting {
			return s.finish(ctx, p, c.ID, "declined", c.State)
		}
	} else {
		if isCaller {
			if _, err := s.pool.Exec(ctx, `UPDATE calls SET caller_left_at = now() WHERE id = $1`, c.ID); err != nil {
				return c, err
			}
		} else if _, err := s.pool.Exec(ctx, `UPDATE call_participants SET state = CASE WHEN state = 'joined' THEN 'left' ELSE 'declined' END, left_at = now()
			WHERE call_id = $1 AND account_id = $2 AND state IN ('joined','invited')`, c.ID, p.AccountID); err != nil {
			return c, err
		}
		n, err := s.load(ctx, c.ID)
		if err != nil {
			return n, err
		}
		if len(n.present()) < 2 {
			out := "completed"
			if reason == "failed" && n.AnsweredAt == nil {
				out = "failed"
			}
			return s.finish(ctx, p, c.ID, out, c.State)
		}
	}
	n, err := s.load(ctx, c.ID)
	if err == nil {
		s.hub.Notify(n.accounts(), map[string]any{"type": "call.update", "call": n})
	}
	return n, err
}

// Decline (callee), Cancel (caller while ringing) and End (anyone in an active call).
func (s *Service) Hangup(ctx context.Context, p auth.Principal, id uuid.UUID, reason string) (Call, error) {
	c, err := s.get(ctx, p, id)
	if err != nil {
		return c, err
	}
	if c.State == "ended" {
		return c, nil // idempotent
	}
	if c.Group {
		return s.groupHangup(ctx, p, c, reason)
	}
	outcome := "completed"
	switch {
	case reason == "failed":
		outcome = "failed"
	case c.State == "ringing" && p.AccountID == c.CallerID:
		outcome = "cancelled"
	case c.State == "ringing":
		outcome = "declined"
		if _, err := s.pool.Exec(ctx, `UPDATE call_participants SET state = 'declined' WHERE call_id = $1 AND account_id = $2`, id, p.AccountID); err != nil {
			return c, err
		}
	}
	return s.finish(ctx, p, id, outcome, c.State)
}

func (s *Service) finish(ctx context.Context, p auth.Principal, id uuid.UUID, outcome, fromState string) (Call, error) {
	s.stopTimer(id)
	tag, err := s.pool.Exec(ctx, `UPDATE calls SET state = 'ended', outcome = $2, ended_at = now() WHERE id = $1 AND state = $3`, id, outcome, fromState)
	if err != nil {
		return Call{}, err
	}
	_, _ = s.pool.Exec(ctx, `UPDATE call_participants SET state = 'left', left_at = now() WHERE call_id = $1 AND state = 'joined'`, id)
	c, err := s.load(ctx, id)
	if err != nil || tag.RowsAffected() == 0 {
		return c, err
	}
	s.hub.Notify(c.accounts(), map[string]any{"type": "call.update", "call": c})
	fields := map[string]any{"call_id": c.ID, "video": c.Video, "outcome": outcome, "caller": c.CallerID, "group": c.Group}
	if c.AnsweredAt != nil && c.EndedAt != nil {
		fields["duration_s"] = int(c.EndedAt.Sub(*c.AnsweredAt).Seconds())
	}
	s.convs.RecordCall(ctx, auth.Principal{AccountID: c.CallerID, DeviceID: c.CallerDevice}, c.ConversationID, fields)
	return c, nil
}

// SignalInput carries WebRTC negotiation data (SDP offer/answer, ICE candidates, media state).
type SignalInput struct {
	Kind string          `json:"kind"` // offer | answer | ice | media | restart
	Data json.RawMessage `json:"data"`
	To   *uuid.UUID      `json:"to,omitempty"` // group calls: the participant this is for (media: everyone)
}

// Signal relays negotiation data to the other joined participants. Only the caller's device
// and the device that answered may signal, and only while the call is live.
func (s *Service) Signal(ctx context.Context, p auth.Principal, id uuid.UUID, in SignalInput) error {
	switch in.Kind {
	case "offer", "answer", "ice", "media", "restart":
	default:
		return apperr.Invalid("invalid_signal", "Unknown signal")
	}
	if len(in.Data) == 0 || len(in.Data) > maxSignalLen || !json.Valid(in.Data) {
		return apperr.Invalid("invalid_signal", "Invalid signal data")
	}
	c, err := s.get(ctx, p, id)
	if err != nil {
		return err
	}
	if c.State != "active" {
		return apperr.Conflict("call_not_active", "The call isn't connected")
	}
	var targets []uuid.UUID
	if c.Group {
		if !c.inCall(p) {
			return apperr.Forbidden("other_device", "You're not in this call")
		}
		for _, x := range c.present() {
			if x != p.AccountID && (in.To == nil || *in.To == x) {
				targets = append(targets, x)
			}
		}
		if in.To != nil && len(targets) == 0 {
			return nil // they just left: drop it
		}
		if in.To == nil && in.Kind != "media" {
			return apperr.Invalid("invalid_signal", "Group call signals need a recipient")
		}
	} else if p.AccountID == c.CallerID {
		if p.DeviceID != c.CallerDevice {
			return apperr.Forbidden("other_device", "This call is on another device")
		}
		for _, x := range c.Participants {
			if x.State == "joined" {
				targets = append(targets, x.AccountID)
			}
		}
	} else {
		me := c.participant(p.AccountID)
		if me == nil || me.State != "joined" || me.DeviceID == nil || *me.DeviceID != p.DeviceID {
			return apperr.Forbidden("other_device", "This call is on another device")
		}
		targets = []uuid.UUID{c.CallerID}
	}
	s.hub.Notify(targets, map[string]any{"type": "call.signal", "call_id": id, "from": p.AccountID, "from_device": p.DeviceID, "kind": in.Kind, "data": in.Data})
	return nil
}

// History lists the user's recent calls.
func (s *Service) History(ctx context.Context, p auth.Principal) ([]Call, error) {
	rows, err := s.pool.Query(ctx, `SELECT c.id FROM calls c WHERE c.caller_id = $1 OR EXISTS
		(SELECT 1 FROM call_participants x WHERE x.call_id = c.id AND x.account_id = $1) ORDER BY c.created_at DESC LIMIT 100`, p.AccountID)
	if err != nil {
		return nil, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return nil, err
	}
	out := []Call{}
	for _, id := range ids {
		if c, err := s.load(ctx, id); err == nil {
			out = append(out, c)
		}
	}
	return out, nil
}

// Active returns the user's ringing/active call, if any (for reconnecting after an app restart).
func (s *Service) Active(ctx context.Context, p auth.Principal) (*Call, error) {
	var id uuid.UUID
	err := s.pool.QueryRow(ctx, `SELECT c.id FROM calls c WHERE c.state <> 'ended' AND (c.caller_id = $1 OR EXISTS
		(SELECT 1 FROM call_participants x WHERE x.call_id = c.id AND x.account_id = $1 AND x.state IN ('invited','joined')))
		AND NOT (c.caller_id = $1 AND c.caller_left_at IS NOT NULL)
		ORDER BY c.created_at DESC LIMIT 1`, p.AccountID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	c, err := s.load(ctx, id)
	return &c, err
}

// Sweep ends calls left ringing/active by a server restart or vanished clients.
func (s *Service) Sweep(ctx context.Context) {
	rows, err := s.pool.Query(ctx, `SELECT id, state FROM calls WHERE (state = 'ringing' AND created_at < now() - $1::interval)
		OR (state = 'active' AND answered_at < now() - interval '6 hours')`, fmt.Sprintf("%d seconds", int(s.RingTimeout.Seconds())+15))
	if err != nil {
		return
	}
	type st struct {
		id    uuid.UUID
		state string
	}
	list, _ := pgx.CollectRows(rows, func(r pgx.CollectableRow) (st, error) {
		var x st
		return x, r.Scan(&x.id, &x.state)
	})
	for _, x := range list {
		out := "missed"
		if x.state == "active" {
			out = "completed"
		}
		s.finish(ctx, auth.Principal{}, x.id, out, x.state)
	}
}

func splitList(s string) []string {
	var out []string
	for _, x := range strings.Split(s, ",") {
		if x = strings.TrimSpace(x); x != "" {
			out = append(out, x)
		}
	}
	return out
}

// ParseICE builds the ICE config from comma-separated env values.
func ParseICE(stun, turn, secret string) ICEConfig {
	return ICEConfig{STUN: splitList(stun), TURN: splitList(turn), TURNSecret: secret}
}
