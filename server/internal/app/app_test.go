package app_test

// Integration tests: full HTTP + WebSocket stack against a real PostgreSQL.
// Requires PINGO_TEST_DATABASE_URL (a role with CREATEDB). Each run creates and drops
// its own database. Skipped when the variable is unset.

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"regexp"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/app"
	"pingo/server/internal/config"
	"pingo/server/internal/db"
	"pingo/server/internal/mail"
)

var (
	testPool *pgxpool.Pool
	logBuf   = &syncBuffer{}
	server   *httptest.Server
	theApp   *app.App
	testCfg  config.Config
	mediaDir string
)

type syncBuffer struct {
	mu sync.Mutex
	b  bytes.Buffer
}

func (s *syncBuffer) Write(p []byte) (int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.b.Write(p)
}
func (s *syncBuffer) String() string { s.mu.Lock(); defer s.mu.Unlock(); return s.b.String() }

func TestMain(m *testing.M) {
	admin := os.Getenv("PINGO_TEST_DATABASE_URL")
	if admin == "" {
		fmt.Println("PINGO_TEST_DATABASE_URL not set: skipping integration tests")
		os.Exit(0)
	}
	ctx := context.Background()
	b := make([]byte, 4)
	_, _ = rand.Read(b)
	name := "pingo_test_" + hex.EncodeToString(b)
	conn, err := pgx.Connect(ctx, admin)
	if err != nil {
		panic(err)
	}
	if _, err := conn.Exec(ctx, "CREATE DATABASE "+name); err != nil {
		panic(err)
	}
	u, _ := url.Parse(admin)
	u.Path = "/" + name
	dsn := u.String()
	if err := db.Migrate(ctx, dsn); err != nil {
		panic(err)
	}
	testPool, err = db.Open(ctx, dsn)
	if err != nil {
		panic(err)
	}
	cfg, err := config.Load(func(k string) string {
		return map[string]string{
			"PINGO_ENV": "test", "PINGO_DATABASE_URL": dsn, "PINGO_ADMIN_TOKEN": testAdminToken,
			"PINGO_PASSWORD_PEPPER":   "MDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTIzNDU2Nzg5MDE=",
			"PINGO_ARGON2_MEMORY_KIB": "1024", "PINGO_ARGON2_ITERATIONS": "1",
			"PINGO_ALLOWED_ORIGINS": "http://localhost:5000", "PINGO_MAX_MESSAGE_BYTES": "1024",
			"PINGO_RATE_LIMIT_ENABLED": "false",
		}[k]
	})
	if err != nil {
		panic(err)
	}
	testCfg = cfg
	mediaDir, err = os.MkdirTemp("", "pingo-media-")
	if err != nil {
		panic(err)
	}
	testCfg.MediaDir = mediaDir
	cfg.MediaDir = mediaDir
	cfg.AIModelOverride = theAI
	cfg.AIDailyLimit = 3
	a, err := app.New(cfg, testPool, slog.New(slog.NewJSONHandler(logBuf, &slog.HandlerOptions{Level: slog.LevelDebug})))
	if err != nil {
		panic(err)
	}
	theApp = a
	server = httptest.NewServer(a.Handler)
	code := m.Run()
	server.Close()
	testPool.Close()
	_, _ = conn.Exec(ctx, "DROP DATABASE "+name+" WITH (FORCE)")
	conn.Close(ctx)
	_ = os.RemoveAll(mediaDir)
	os.Exit(code)
}

// --- helpers ---

type client struct {
	t     *testing.T
	token string
}

func (c *client) do(method, path string, body any) (int, map[string]any) {
	c.t.Helper()
	var r io.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		r = bytes.NewReader(b)
	}
	req, _ := http.NewRequest(method, server.URL+path, r)
	req.Header.Set("Content-Type", "application/json")
	if c.token != "" {
		req.Header.Set("Authorization", "Bearer "+c.token)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		c.t.Fatal(err)
	}
	defer res.Body.Close()
	var out map[string]any
	_ = json.NewDecoder(res.Body).Decode(&out)
	return res.StatusCode, out
}

func uniq(prefix string) string {
	b := make([]byte, 3)
	_, _ = rand.Read(b)
	return prefix + hex.EncodeToString(b)
}

func register(t *testing.T, username string) (*client, map[string]any) {
	t.Helper()
	c := &client{t: t}
	email := strings.ToLower(username) + "@example.test"
	st, out := c.do("POST", "/v1/accounts", map[string]any{"email": email, "username": username, "password": "a good password", "display_name": "User " + username, "platform": "android"})
	if st != 201 || out["status"] != "pending_verification" || out["access_token"] != nil {
		t.Fatalf("register %s: %d %v", username, st, out)
	}
	st, out = c.do("POST", "/v1/email/verify", map[string]any{"email": email, "code": mailCode(t, email), "platform": "android"})
	if st != 200 {
		t.Fatalf("verify %s: %d %v", username, st, out)
	}
	c.token = out["access_token"].(string)
	return c, out
}

// mailCode reads the 6-digit code from the newest email to an address (in-memory mailer).
func mailCode(t *testing.T, to string) string {
	t.Helper()
	m, ok := theApp.Mail.(*mail.Memory).Latest(to)
	if !ok {
		t.Fatalf("no email to %s", to)
	}
	code := regexp.MustCompile(`\b\d{6}\b`).FindString(m.Text)
	if code == "" {
		t.Fatalf("no code in email: %q", m.Text)
	}
	return code
}

func payload(text string) []byte {
	b, _ := json.Marshal(map[string]any{"v": 1, "type": "text", "text": text})
	return b
}

// --- tests ---

func TestHealth(t *testing.T) {
	c := &client{t: t}
	if st, out := c.do("GET", "/healthz", nil); st != 200 || out["status"] != "ok" {
		t.Fatalf("healthz: %d %v", st, out)
	}
	if st, out := c.do("GET", "/readyz", nil); st != 200 || out["database"] != "up" {
		t.Fatalf("readyz: %d %v", st, out)
	}
}

func TestRegistrationLoginAndSessions(t *testing.T) {
	name := uniq("reg_")
	c, reg := register(t, strings.ToUpper(name[:1])+name[1:])
	refresh := reg["refresh_token"].(string)

	if st, me := c.do("GET", "/v1/me", nil); st != 200 || me["username"] != strings.ToUpper(name[:1])+name[1:] {
		t.Fatalf("me: %d %v", st, me)
	}
	anon := &client{t: t}
	if st, out := anon.do("POST", "/v1/accounts", map[string]any{"email": "other-" + name + "@example.test", "username": name, "password": "a good password", "display_name": "x"}); st != 409 || out["code"] != "username_taken" {
		t.Fatalf("duplicate (case-insensitive) username: %d %v", st, out)
	}
	if st, out := anon.do("GET", "/v1/usernames/"+name+"/availability", nil); st != 200 || out["available"] != false {
		t.Fatalf("availability: %d %v", st, out)
	}
	if st, out := anon.do("GET", "/v1/usernames/admin/availability", nil); st != 200 || out["available"] != false {
		t.Fatalf("reserved availability: %d %v", st, out)
	}
	if st, out := anon.do("POST", "/v1/accounts", map[string]any{"email": "bad@example.test", "username": "bad..name", "password": "a good password", "display_name": "x"}); st != 422 || out["code"] != "invalid_username" {
		t.Fatalf("invalid username: %d %v", st, out)
	}
	if st, out := anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "wrong password"}); st != 401 || out["code"] != "invalid_credentials" {
		t.Fatalf("wrong password: %d %v", st, out)
	}
	if st, out := anon.do("POST", "/v1/sessions", map[string]any{"username": "nobody_" + name, "password": "wrong password"}); st != 401 || out["code"] != "invalid_credentials" {
		t.Fatalf("unknown user must look identical to wrong password: %d %v", st, out)
	}
	if st, out := anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password", "platform": "ios"}); st != 200 || out["access_token"] == "" {
		t.Fatalf("login: %d %v", st, out)
	}

	// Refresh rotates; replaying the old refresh token revokes the session.
	st, rot := anon.do("POST", "/v1/sessions/refresh", map[string]any{"refresh_token": refresh})
	if st != 200 {
		t.Fatalf("refresh: %d %v", st, rot)
	}
	newAccess := rot["access_token"].(string)
	if st, _ := (&client{t: t, token: newAccess}).do("GET", "/v1/me", nil); st != 200 {
		t.Fatal("rotated access token should work")
	}
	if st, _ := c.do("GET", "/v1/me", nil); st != 401 {
		t.Fatal("old access token must stop working after rotation")
	}
	if st, _ := anon.do("POST", "/v1/sessions/refresh", map[string]any{"refresh_token": refresh}); st != 401 {
		t.Fatal("reused refresh token must be rejected")
	}
	if st, _ := (&client{t: t, token: newAccess}).do("GET", "/v1/me", nil); st != 401 {
		t.Fatal("refresh-token reuse must revoke the whole session")
	}

	// Logout.
	c2, _ := register(t, uniq("lo_"))
	if st, _ := c2.do("DELETE", "/v1/sessions/current", nil); st != 204 {
		t.Fatal("logout failed")
	}
	if st, _ := c2.do("GET", "/v1/me", nil); st != 401 {
		t.Fatal("token must be invalid after logout")
	}

	// Passwords are stored only as Argon2id hashes.
	var hash string
	if err := testPool.QueryRow(context.Background(), `SELECT p.hash FROM password_credentials p JOIN usernames u ON u.account_id = p.account_id WHERE u.normalized = $1`, name).Scan(&hash); err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(hash, "$argon2id$") || strings.Contains(hash, "a good password") {
		t.Fatalf("password not stored as argon2id hash: %s", hash)
	}
}

func TestProfileAndSearch(t *testing.T) {
	prefix := uniq("srch")
	a, _ := register(t, prefix+"_alice")
	register(t, prefix+"_bob")
	register(t, prefix+"xbob") // must not match "_" literally as a wildcard

	if st, out := a.do("PATCH", "/v1/me", map[string]any{"display_name": "  Alice A ", "bio": "hello"}); st != 200 || out["display_name"] != "Alice A" || out["bio"] != "hello" {
		t.Fatalf("update profile: %d %v", st, out)
	}
	if st, out := a.do("PATCH", "/v1/me", map[string]any{"display_name": ""}); st != 422 {
		t.Fatalf("empty display name accepted: %d %v", st, out)
	}
	if st, out := a.do("PATCH", "/v1/me", map[string]any{"bio": strings.Repeat("b", 161)}); st != 422 {
		t.Fatalf("long bio accepted: %d %v", st, out)
	}
	if st, out := a.do("PATCH", "/v1/me", map[string]any{"is_admin": true}); st != 400 {
		t.Fatalf("unknown field accepted: %d %v", st, out)
	}

	st, out := a.do("GET", "/v1/users?query="+prefix+"_", nil)
	users := out["users"].([]any)
	if st != 200 || len(users) != 1 || users[0].(map[string]any)["username"] != prefix+"_bob" {
		t.Fatalf("search should return only %s_bob (excluding self and LIKE wildcards): %v", prefix, out)
	}
	if st, out := a.do("GET", "/v1/users/"+prefix+"_bob", nil); st != 200 || out["display_name"] != "User "+prefix+"_bob" {
		t.Fatalf("get user: %d %v", st, out)
	}
	if st, _ := a.do("GET", "/v1/users/nobody_"+prefix, nil); st != 404 {
		t.Fatal("unknown user should 404")
	}
	if st, _ := (&client{t: t}).do("GET", "/v1/users?query=ab", nil); st != 401 {
		t.Fatal("search requires auth")
	}
}

func TestDirectConversationMessaging(t *testing.T) {
	ctx := context.Background()
	aliceName, bobName := uniq("al_"), uniq("bo_")
	alice, aReg := register(t, aliceName)
	bob, bReg := register(t, bobName)
	eve, _ := register(t, uniq("ev_"))

	st, conv := alice.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": bobName})
	if st != 200 || conv["my_state"] != "active" {
		t.Fatalf("create direct: %d %v", st, conv)
	}
	id := conv["id"].(string)
	if st, again := alice.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": bobName}); st != 200 || again["id"] != id {
		t.Fatal("creating the same direct conversation twice must return the same one")
	}
	// Your own username opens "Message yourself" (a separate one-person chat).
	if st, self := alice.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": aliceName}); (st != 200 && st != 201) || self["id"] == id {
		t.Fatalf("message yourself: %d", st)
	}

	// Bob sees a message request.
	_, list := bob.do("GET", "/v1/conversations", nil)
	bc := list["conversations"].([]any)
	if len(bc) != 1 || bc[0].(map[string]any)["my_state"] != "requested" {
		t.Fatalf("bob should see a message request: %v", list)
	}

	// Send + idempotent retry.
	canary := "CANARY-" + uuid.NewString()
	cmid := uuid.Must(uuid.NewV7()).String()
	msg := map[string]any{"client_msg_id": cmid, "envelope": "plain-v0", "payload": payload(canary)}
	st, m1 := alice.do("POST", "/v1/conversations/"+id+"/messages", msg)
	if st != 201 || m1["seq"].(float64) != 1 {
		t.Fatalf("send: %d %v", st, m1)
	}
	st, m2 := alice.do("POST", "/v1/conversations/"+id+"/messages", msg)
	if st != 200 || m2["seq"] != m1["seq"] {
		t.Fatalf("retry must return original message, got %d %v", st, m2)
	}
	var count int
	_ = testPool.QueryRow(ctx, `SELECT count(*) FROM messages WHERE conversation_id = $1`, id).Scan(&count)
	if count != 1 {
		t.Fatalf("expected exactly one stored message, got %d", count)
	}

	// Validation.
	for _, bad := range []map[string]any{
		{"client_msg_id": uuid.NewString(), "envelope": "plain-v0", "payload": []byte{}},
		{"client_msg_id": uuid.NewString(), "envelope": "rot13", "payload": payload("x")},
		{"envelope": "plain-v0", "payload": payload("x")},
	} {
		if st, out := alice.do("POST", "/v1/conversations/"+id+"/messages", bad); st != 422 {
			t.Fatalf("invalid message accepted: %d %v", st, out)
		}
	}
	if st, _ := alice.do("POST", "/v1/conversations/"+id+"/messages", map[string]any{"client_msg_id": uuid.NewString(), "envelope": "plain-v0", "payload": bytes.Repeat([]byte("x"), 2000)}); st != 413 {
		t.Fatal("oversized payload must be rejected")
	}

	// Non-members can't see or post.
	if st, _ := eve.do("GET", "/v1/conversations/"+id+"/messages", nil); st != 404 {
		t.Fatal("non-member must get 404")
	}
	if st, _ := eve.do("POST", "/v1/conversations/"+id+"/messages", msg); st != 404 {
		t.Fatal("non-member must not post")
	}

	// Bob reads history; payload is returned verbatim (opaque).
	_, hist := bob.do("GET", "/v1/conversations/"+id+"/messages?after_seq=0", nil)
	ms := hist["messages"].([]any)
	got := ms[0].(map[string]any)
	if len(ms) != 1 || got["sender_id"] != aReg["account_id"] || !strings.Contains(decodePayload(t, got["payload"]), canary) {
		t.Fatalf("history: %v", hist)
	}

	// Delivery receipt.
	if st, out := bob.do("POST", "/v1/conversations/"+id+"/ack", map[string]any{"up_to_seq": 99}); st != 200 || out["delivered_seq"].(float64) != 1 {
		t.Fatalf("ack should clamp to head seq: %d %v", st, out)
	}
	_, ac := alice.do("GET", "/v1/conversations/"+id, nil)
	for _, mm := range ac["members"].([]any) {
		mem := mm.(map[string]any)
		if mem["account_id"] == bReg["account_id"] && mem["delivered_seq"].(float64) != 1 {
			t.Fatalf("alice should see bob delivered seq 1: %v", ac)
		}
	}

	// Bob replying accepts the request.
	if st, _ := bob.do("POST", "/v1/conversations/"+id+"/messages", map[string]any{"client_msg_id": uuid.Must(uuid.NewV7()).String(), "envelope": "plain-v0", "payload": payload("hi")}); st != 201 {
		t.Fatal("bob reply failed")
	}
	if _, bc := bob.do("GET", "/v1/conversations/"+id, nil); bc["my_state"] != "active" {
		t.Fatalf("reply should accept request: %v", bc)
	}

	// Concurrent sends get unique, gap-free seqs.
	var wg sync.WaitGroup
	for i := 0; i < 20; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			alice.do("POST", "/v1/conversations/"+id+"/messages", map[string]any{"client_msg_id": uuid.Must(uuid.NewV7()).String(), "envelope": "plain-v0", "payload": payload(fmt.Sprint(i))})
		}(i)
	}
	wg.Wait()
	_, all := alice.do("GET", "/v1/conversations/"+id+"/messages?after_seq=0&limit=500", nil)
	seqs := all["messages"].([]any)
	if len(seqs) != 22 {
		t.Fatalf("expected 22 messages, got %d", len(seqs))
	}
	for i, x := range seqs {
		if int(x.(map[string]any)["seq"].(float64)) != i+1 {
			t.Fatalf("seq gap/disorder at %d", i)
		}
	}
	// Backwards paging.
	_, page := alice.do("GET", "/v1/conversations/"+id+"/messages?before_seq=22&limit=5", nil)
	pm := page["messages"].([]any)
	if len(pm) != 5 || pm[0].(map[string]any)["seq"].(float64) != 17 || pm[4].(map[string]any)["seq"].(float64) != 21 {
		t.Fatalf("before_seq paging wrong: %v", page)
	}

	// The canary text must never appear in server logs (AC-SEC-2).
	if strings.Contains(logBuf.String(), canary) {
		t.Fatal("message content leaked into server logs")
	}
}

func decodePayload(t *testing.T, v any) string {
	t.Helper()
	var b []byte
	raw, _ := json.Marshal(v)
	if err := json.Unmarshal(raw, &b); err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func TestWebSocketRealtime(t *testing.T) {
	aliceName, bobName := uniq("wa_"), uniq("wb_")
	alice, _ := register(t, aliceName)
	bob, _ := register(t, bobName)
	_, conv := alice.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": bobName})
	id := conv["id"].(string)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	wsURL := "ws" + strings.TrimPrefix(server.URL, "http") + "/v1/ws"

	// Bad token → close 4001.
	bad, _, err := websocket.Dial(ctx, wsURL, nil)
	if err != nil {
		t.Fatal(err)
	}
	_ = bad.Write(ctx, websocket.MessageText, []byte(`{"type":"auth","token":"nope"}`))
	if _, _, err := bad.Read(ctx); websocket.CloseStatus(err) != 4001 {
		t.Fatalf("expected close 4001, got %v", err)
	}

	// Disallowed browser origin is rejected.
	if _, _, err := websocket.Dial(ctx, wsURL, &websocket.DialOptions{HTTPHeader: http.Header{"Origin": {"https://evil.example"}}}); err == nil {
		t.Fatal("foreign origin must be rejected")
	}

	ws, _, err := websocket.Dial(ctx, wsURL, &websocket.DialOptions{HTTPHeader: http.Header{"Origin": {"http://localhost:5000"}}})
	if err != nil {
		t.Fatal(err)
	}
	defer ws.CloseNow()
	_ = ws.Write(ctx, websocket.MessageText, []byte(`{"type":"auth","token":"`+bob.token+`"}`))
	read := func() map[string]any {
		_, data, err := ws.Read(ctx)
		if err != nil {
			t.Fatal(err)
		}
		var m map[string]any
		_ = json.Unmarshal(data, &m)
		return m
	}
	if m := read(); m["type"] != "ready" {
		t.Fatalf("expected ready, got %v", m)
	}
	_ = ws.Write(ctx, websocket.MessageText, []byte(`{"type":"ping"}`))
	if m := read(); m["type"] != "pong" {
		t.Fatalf("expected pong, got %v", m)
	}

	start := time.Now()
	alice.do("POST", "/v1/conversations/"+id+"/messages", map[string]any{"client_msg_id": uuid.Must(uuid.NewV7()).String(), "envelope": "plain-v0", "payload": payload("realtime hello")})
	ev := read()
	if ev["type"] != "message.new" || ev["conversation_id"] != id {
		t.Fatalf("expected message.new, got %v", ev)
	}
	if !strings.Contains(decodePayload(t, ev["message"].(map[string]any)["payload"]), "realtime hello") {
		t.Fatalf("payload missing in event: %v", ev)
	}
	t.Logf("send→receive latency (local): %v", time.Since(start))

	bob.do("POST", "/v1/conversations/"+id+"/ack", map[string]any{"up_to_seq": 1})
	if ev := read(); ev["type"] != "delivery.update" || ev["delivered_seq"].(float64) != 1 {
		t.Fatalf("expected delivery.update, got %v", ev)
	}
}

func TestRateLimitingBlocksLoginFlood(t *testing.T) {
	cfg := testCfg
	cfg.RateLimits = true
	la, err := app.New(cfg, testPool, slog.New(slog.NewJSONHandler(io.Discard, nil)))
	if err != nil {
		t.Fatal(err)
	}
	limited := httptest.NewServer(la.Handler)
	defer limited.Close()
	var last int
	for i := 0; i < 15; i++ {
		res, err := http.Post(limited.URL+"/v1/sessions", "application/json", strings.NewReader(`{"username":"nobody_x","password":"whatever pw"}`))
		if err != nil {
			t.Fatal(err)
		}
		res.Body.Close()
		last = res.StatusCode
	}
	if last != 429 {
		t.Fatalf("expected 429 after a login flood, got %d", last)
	}
}
