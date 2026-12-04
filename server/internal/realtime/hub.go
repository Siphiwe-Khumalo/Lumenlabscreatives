// Package realtime is the WebSocket gateway. Events are *hints*: clients always
// reconcile from the REST API by seq, so a dropped event never loses data (ADR-006).
//
// Single-instance for now: cross-instance fan-out via Redis pub/sub is required
// before running more than one pingod replica.
package realtime

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/url"
	"sync"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"

	"pingo/server/internal/auth"
)

const (
	authTimeout  = 10 * time.Second
	writeTimeout = 10 * time.Second
	pingInterval = 25 * time.Second
	sendBuffer   = 256
	readLimit    = 16 * 1024
)

// ClientEventHandler processes events sent by clients (e.g. typing indicators).
type ClientEventHandler func(ctx context.Context, p auth.Principal, eventType string, raw json.RawMessage)

// Hub tracks live connections per account.
type Hub struct {
	mu      sync.RWMutex
	clients map[uuid.UUID]map[*client]struct{}
	logger  *slog.Logger
	onEvent ClientEventHandler
}

type client struct {
	p      auth.Principal
	send   chan []byte
	cancel context.CancelFunc
	once   sync.Once
}

func (c *client) close() { c.once.Do(c.cancel) }

// NewHub creates an empty hub.
func NewHub(logger *slog.Logger) *Hub {
	return &Hub{clients: map[uuid.UUID]map[*client]struct{}{}, logger: logger}
}

// OnClientEvent sets the handler for client-originated events.
func (h *Hub) OnClientEvent(fn ClientEventHandler) { h.onEvent = fn }

// Notify implements conversations.Notifier. Slow clients are disconnected rather than
// blocking delivery; they resync on reconnect.
func (h *Hub) Notify(accountIDs []uuid.UUID, event any) {
	b, err := json.Marshal(event)
	if err != nil {
		h.logger.Error("realtime: marshal event", "err", err)
		return
	}
	h.NotifyExcept(accountIDs, uuid.Nil, b)
}

// NotifyExcept sends a pre-encoded event to all connections of the accounts except one device.
func (h *Hub) NotifyExcept(accountIDs []uuid.UUID, exceptDevice uuid.UUID, b []byte) {
	h.mu.RLock()
	defer h.mu.RUnlock()
	for _, id := range accountIDs {
		for c := range h.clients[id] {
			if c.p.DeviceID == exceptDevice {
				continue
			}
			select {
			case c.send <- b:
			default:
				c.close()
			}
		}
	}
}

// Connected reports whether an account has at least one live connection.
func (h *Hub) Connected(accountID uuid.UUID) bool {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.clients[accountID]) > 0
}

func (h *Hub) add(c *client) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.clients[c.p.AccountID] == nil {
		h.clients[c.p.AccountID] = map[*client]struct{}{}
	}
	h.clients[c.p.AccountID][c] = struct{}{}
}

func (h *Hub) remove(c *client) {
	h.mu.Lock()
	defer h.mu.Unlock()
	delete(h.clients[c.p.AccountID], c)
	if len(h.clients[c.p.AccountID]) == 0 {
		delete(h.clients, c.p.AccountID)
	}
}

// originPatterns converts configured origins (scheme://host:port) to the host patterns the
// websocket library expects. Native mobile clients send no Origin and are always allowed.
func originPatterns(origins []string) []string {
	var out []string
	for _, o := range origins {
		if o == "*" {
			out = append(out, "*")
			continue
		}
		if u, err := url.Parse(o); err == nil && u.Host != "" {
			out = append(out, u.Host)
		}
	}
	return out
}

// Handler serves GET /v1/ws. Protocol (JSON text frames):
//
//	client → {"type":"auth","token":"<access token>"}  (first frame, within 10 s)
//	server → {"type":"ready","account_id":..., "device_id":...}
//	server → message.new | delivery.update | conversation.updated | typing | ...
func (h *Hub) Handler(a auth.Authenticator, allowedOrigins []string) http.HandlerFunc {
	patterns := originPatterns(allowedOrigins)
	return func(w http.ResponseWriter, r *http.Request) {
		conn, err := websocket.Accept(w, r, &websocket.AcceptOptions{OriginPatterns: patterns})
		if err != nil {
			return // Accept already wrote the HTTP error
		}
		conn.SetReadLimit(readLimit)
		ctx, cancel := context.WithCancel(context.Background())
		defer cancel()

		p, ok := h.authenticate(ctx, conn, a)
		if !ok {
			return
		}
		c := &client{p: p, send: make(chan []byte, sendBuffer), cancel: cancel}
		h.add(c)
		defer h.remove(c)

		ready, _ := json.Marshal(map[string]any{"type": "ready", "account_id": p.AccountID, "device_id": p.DeviceID})
		c.send <- ready

		go h.writeLoop(ctx, conn, c)
		h.readLoop(ctx, conn, c)
		conn.Close(websocket.StatusNormalClosure, "")
	}
}

func (h *Hub) authenticate(ctx context.Context, conn *websocket.Conn, a auth.Authenticator) (auth.Principal, bool) {
	actx, cancel := context.WithTimeout(ctx, authTimeout)
	defer cancel()
	_, data, err := conn.Read(actx)
	if err != nil {
		conn.Close(websocket.StatusPolicyViolation, "auth timeout")
		return auth.Principal{}, false
	}
	var msg struct {
		Type  string `json:"type"`
		Token string `json:"token"`
	}
	if json.Unmarshal(data, &msg) != nil || msg.Type != "auth" || msg.Token == "" {
		conn.Close(websocket.StatusPolicyViolation, "expected auth frame")
		return auth.Principal{}, false
	}
	p, err := a.Authenticate(actx, msg.Token)
	if err != nil {
		conn.Close(4001, "unauthenticated") // app-defined close code: refresh token and reconnect
		return auth.Principal{}, false
	}
	return p, true
}

func (h *Hub) writeLoop(ctx context.Context, conn *websocket.Conn, c *client) {
	ticker := time.NewTicker(pingInterval)
	defer ticker.Stop()
	defer c.close()
	for {
		select {
		case <-ctx.Done():
			return
		case b := <-c.send:
			wctx, cancel := context.WithTimeout(ctx, writeTimeout)
			err := conn.Write(wctx, websocket.MessageText, b)
			cancel()
			if err != nil {
				return
			}
		case <-ticker.C:
			pctx, cancel := context.WithTimeout(ctx, writeTimeout)
			err := conn.Ping(pctx)
			cancel()
			if err != nil {
				return
			}
		}
	}
}

func (h *Hub) readLoop(ctx context.Context, conn *websocket.Conn, c *client) {
	for {
		_, data, err := conn.Read(ctx)
		if err != nil {
			return
		}
		var env struct {
			Type string `json:"type"`
		}
		if json.Unmarshal(data, &env) != nil {
			continue
		}
		if env.Type == "ping" {
			select {
			case c.send <- []byte(`{"type":"pong"}`):
			default:
			}
			continue
		}
		if h.onEvent != nil {
			h.onEvent(ctx, c.p, env.Type, data)
		}
	}
}
