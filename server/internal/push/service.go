package push

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/conversations"
	"pingo/server/internal/httpx"
)

// Hub is the realtime notifier this wraps.
type Hub interface {
	Notify(accountIDs []uuid.UUID, event any)
	Connected(accountID uuid.UUID) bool
}

// Service stores device push tokens and wakes devices that aren't connected. It wraps the
// realtime hub's Notify, so every module's events are covered without changes.
type Service struct {
	pool   *pgxpool.Pool
	hub    Hub
	sender Sender // nil = push disabled (no credentials configured)

	// CallLabel names an incoming call for the ringing screen (caller or group name, "voice
	// call"/"video call"). Sent sealed to each device; set by the app.
	CallLabel func(call any) (title, body string)

	// MessageLabel names a new message for the notification ("Lerato" / "Res Squad",
	// "New message" / "Lerato: New message"). Sent sealed to each phone; set by the app.
	MessageLabel func(m conversations.Message) (title, body string)
	// Muted reports who muted a conversation: they get the message in the app but no push.
	Muted  func(conversationID uuid.UUID) map[uuid.UUID]bool
	log    *slog.Logger
	mu     sync.Mutex
	recent map[string]time.Time // throttle: one "new message" push per account per 15 s
}

func NewService(pool *pgxpool.Pool, hub Hub, sender Sender, log *slog.Logger) *Service {
	return &Service{pool: pool, hub: hub, sender: sender, log: log, recent: map[string]time.Time{}}
}

func (s *Service) Enabled() bool { return s.sender != nil }

// SetSender swaps the sender (tests).
func (s *Service) SetSender(x Sender) { s.sender = x }

// Notify delivers the realtime event, then pushes to recipients with no live connection.
func (s *Service) Notify(ids []uuid.UUID, event any) {
	s.hub.Notify(ids, event)
	if s.sender == nil {
		return
	}
	ev, ok := event.(map[string]any)
	if !ok {
		return
	}
	var msg Message
	var targets []uuid.UUID
	switch ev["type"] {
	case "message.new":
		m, ok := ev["message"].(conversations.Message)
		if !ok || m.Type != "user" {
			return
		}
		msg = Message{Kind: "message", Title: "Pingo", Body: "New message", TTL: 24 * time.Hour}
		if s.MessageLabel != nil {
			if t, b := s.MessageLabel(m); t != "" {
				// Sender (and group) names, sealed per phone; the conversation id groups alerts.
				msg.Private = map[string]any{"t": t, "b": b, "c": m.ConversationID.String()}
			}
		}
		var muted map[uuid.UUID]bool
		if s.Muted != nil {
			muted = s.Muted(m.ConversationID)
		}
		for _, id := range ids {
			if id != m.SenderID && !s.hub.Connected(id) && !muted[id] {
				targets = append(targets, id)
			}
		}
	case "call.incoming":
		msg = Message{Kind: "call", Title: "Pingo", Body: "Incoming call", TTL: 60 * time.Second}
		if s.CallLabel != nil {
			if t, b := s.CallLabel(ev["call"]); t != "" {
				msg.Private = map[string]any{"t": t, "b": b}
			}
		}
		for _, id := range ids {
			if !s.hub.Connected(id) {
				targets = append(targets, id)
			}
		}
	case "call.update":
		// The call stopped ringing (answered, declined, cancelled, missed): stop the ringing
		// screen on phones that aren't connected.
		if !callStoppedRinging(ev["call"]) {
			return
		}
		msg = Message{Kind: "call_end", Title: "Pingo", Body: "", TTL: 60 * time.Second}
		info := readCall(ev["call"])
		missed := info.State == "ended" && (info.Outcome == "missed" || info.Outcome == "cancelled")
		if missed && s.CallLabel != nil {
			if t, b := s.CallLabel(ev["call"]); t != "" {
				// Leaves a "Missed call" notification on phones that never answered.
				what := "Missed voice call"
				if strings.Contains(strings.ToLower(b), "video") {
					what = "Missed video call"
				}
				if strings.Contains(b, "group") {
					what = strings.Replace(what, "Missed ", "Missed group ", 1)
				}
				msg.Private = map[string]any{"t": t, "b": what, "m": "1"}
			}
		}
		for _, id := range ids {
			if s.hub.Connected(id) || (missed && !info.unanswered(id)) {
				continue
			}
			targets = append(targets, id)
		}
	default:
		return
	}
	if len(targets) == 0 {
		return
	}
	go s.send(targets, msg)
}

type callInfo struct {
	State        string    `json:"state"`
	Outcome      string    `json:"outcome"`
	CallerID     uuid.UUID `json:"caller_id"`
	Participants []struct {
		AccountID uuid.UUID `json:"account_id"`
		State     string    `json:"state"`
	} `json:"participants"`
}

func readCall(c any) callInfo {
	var x callInfo
	if b, err := json.Marshal(c); err == nil {
		_ = json.Unmarshal(b, &x)
	}
	return x
}

// unanswered: someone who was rung and never picked up (or declined).
func (c callInfo) unanswered(id uuid.UUID) bool {
	for _, p := range c.Participants {
		if p.AccountID == id {
			return p.State == "invited"
		}
	}
	return false
}

// callStoppedRinging reads the call's state without importing the calls package.
func callStoppedRinging(c any) bool {
	b, err := json.Marshal(c)
	if err != nil {
		return false
	}
	var x struct {
		State string `json:"state"`
		Group bool   `json:"group"`
	}
	// Group calls keep ringing the others after the first person joins.
	return json.Unmarshal(b, &x) == nil && (x.State == "ended" || (x.State == "active" && !x.Group))
}

// SendTest pushes a test notification to one device after a short delay (so the person can
// leave the app first: Android doesn't show these while the app is open).
func (s *Service) SendTest(device uuid.UUID) error {
	if s.sender == nil {
		return &apperr.Error{Status: 503, Code: "push_unavailable", Detail: "Notifications aren't set up on this server"}
	}
	if !s.allow("t:"+device.String(), 20*time.Second) {
		return apperr.RateLimited()
	}
	var token string
	if err := s.pool.QueryRow(context.Background(), `SELECT token FROM push_tokens WHERE device_id = $1`, device).Scan(&token); err != nil {
		return &apperr.Error{Status: 409, Code: "no_push_token", Detail: "This phone isn't registered for notifications. Allow notifications for Pingo in your phone's settings, then reopen Pingo."}
	}
	go func() {
		time.Sleep(5 * time.Second)
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()
		if err := s.sender.Send(ctx, token, Message{Kind: "test", Title: "Pingo", Body: "Notifications are working ✓", TTL: time.Hour}); err != nil {
			s.log.Warn("push test failed", "err", err)
		}
	}()
	return nil
}

func (s *Service) allow(key string, every time.Duration) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if t, ok := s.recent[key]; ok && time.Since(t) < every {
		return false
	}
	s.recent[key] = time.Now()
	if len(s.recent) > 10000 {
		s.recent = map[string]time.Time{}
	}
	return true
}

func (s *Service) send(accounts []uuid.UUID, m Message) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	// Only devices still signed in: a logged-out phone gets nothing.
	rows, err := s.pool.Query(ctx, `SELECT t.device_id, t.token, t.seal_key FROM push_tokens t WHERE t.account_id = ANY($1)
		AND EXISTS (SELECT 1 FROM sessions x WHERE x.device_id = t.device_id AND x.revoked_at IS NULL)`, accounts)
	if err != nil {
		return
	}
	type tok struct {
		dev   uuid.UUID
		token string
		key   []byte
	}
	list, _ := pgx.CollectRows(rows, func(r pgx.CollectableRow) (tok, error) {
		var t tok
		return t, r.Scan(&t.dev, &t.token, &t.key)
	})
	for _, t := range list {
		// At most one "new message" alert per device every 15 s (a burst of messages = one buzz).
		if m.Kind == "message" && !s.allow("m:"+t.dev.String(), 15*time.Second) {
			continue
		}
		dm := m
		if m.Private != nil && len(t.key) == 32 {
			if sealed, err := seal(t.key, m.Private); err == nil {
				dm.sealed = sealed
			}
		}
		if err := s.sender.Send(ctx, t.token, dm); errors.Is(err, ErrUnregistered) {
			_, _ = s.pool.Exec(ctx, `DELETE FROM push_tokens WHERE device_id = $1`, t.dev)
		} else if err != nil {
			s.log.Warn("push failed", "kind", m.Kind, "err", err) // never logs tokens
		}
	}
}

// Broadcast sends an official-account notification ("Pingo ✓: <title>") to every signed-in
// phone, except accounts in except(). Runs in the background.
func (s *Service) Broadcast(title, body string, except func() map[string]bool) {
	if s.sender == nil {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
		defer cancel()
		skip := map[string]bool{}
		if except != nil {
			skip = except()
		}
		rows, err := s.pool.Query(ctx, `SELECT t.device_id, t.account_id, t.token FROM push_tokens t
			WHERE EXISTS (SELECT 1 FROM sessions x WHERE x.device_id = t.device_id AND x.revoked_at IS NULL)`)
		if err != nil {
			return
		}
		type tok struct {
			dev, acc uuid.UUID
			token    string
		}
		list, _ := pgx.CollectRows(rows, func(r pgx.CollectableRow) (tok, error) {
			var t tok
			return t, r.Scan(&t.dev, &t.acc, &t.token)
		})
		m := Message{Kind: "announcement", Title: title, Body: body, TTL: 72 * time.Hour}
		for _, t := range list {
			if skip[t.acc.String()] {
				continue
			}
			if err := s.sender.Send(ctx, t.token, m); errors.Is(err, ErrUnregistered) {
				_, _ = s.pool.Exec(ctx, `DELETE FROM push_tokens WHERE device_id = $1`, t.dev)
			}
		}
	}()
}

// Routes: the app registers/removes this device's token.
func (s *Service) Routes(mux *http.ServeMux, a auth.Authenticator) {
	mux.HandleFunc("PUT /v1/devices/push-token", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		var in struct {
			Platform string `json:"platform"`
			Token    string `json:"token"`
			Key      string `json:"key"` // base64, 32 bytes: seals caller names for this device
		}
		if err := httpx.Decode(w, r, &in); err != nil {
			httpx.Error(w, r, err)
			return
		}
		if (in.Platform != "android" && in.Platform != "ios" && in.Platform != "web") || len(in.Token) < 20 || len(in.Token) > 4096 {
			httpx.Error(w, r, apperr.Invalid("invalid_token", "Invalid push token"))
			return
		}
		var key []byte
		if in.Key != "" {
			k, err := base64.StdEncoding.DecodeString(in.Key)
			if err != nil || len(k) != 32 {
				httpx.Error(w, r, apperr.Invalid("invalid_key", "Invalid notification key"))
				return
			}
			key = k
		}
		_, err := s.pool.Exec(r.Context(), `INSERT INTO push_tokens (device_id, account_id, platform, token, seal_key) VALUES ($1, $2, $3, $4, $5)
			ON CONFLICT (device_id) DO UPDATE SET account_id = EXCLUDED.account_id, platform = EXCLUDED.platform, token = EXCLUDED.token,
			  seal_key = COALESCE(EXCLUDED.seal_key, push_tokens.seal_key), updated_at = now()`,
			p.DeviceID, p.AccountID, in.Platform, in.Token, key)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		// The same token on another device row (reinstall) must not receive this account's pushes twice.
		_, _ = s.pool.Exec(r.Context(), `DELETE FROM push_tokens WHERE token = $1 AND device_id <> $2`, in.Token, p.DeviceID)
		httpx.JSON(w, http.StatusOK, map[string]any{"enabled": s.Enabled()})
	}))
	mux.HandleFunc("POST /v1/devices/push-test", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		if err := s.SendTest(p.DeviceID); err != nil {
			httpx.Error(w, r, err)
			return
		}
		w.WriteHeader(http.StatusAccepted)
	}))
	mux.HandleFunc("DELETE /v1/devices/push-token", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		_, _ = s.pool.Exec(r.Context(), `DELETE FROM push_tokens WHERE device_id = $1`, p.DeviceID)
		w.WriteHeader(http.StatusNoContent)
	}))
}

// Log is a Sender for local development: records that a push would be sent (no tokens logged).
type Log struct{ L *slog.Logger }

func (l Log) Name() string { return "log" }
func (l Log) Send(_ context.Context, _ string, m Message) error {
	l.L.Info("push (dev log)", "kind", m.Kind, "body", m.Body)
	return nil
}
