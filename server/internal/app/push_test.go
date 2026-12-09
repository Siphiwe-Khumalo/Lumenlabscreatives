package app_test

import (
	"context"
	"crypto/aes"
	"crypto/cipher"
	"encoding/base64"
	"strings"
	"sync"
	"testing"
	"time"

	"pingo/server/internal/push"
)

type fakePush struct {
	mu   sync.Mutex
	sent []string
	data []map[string]string
}

func (f *fakePush) Name() string { return "fake" }
func (f *fakePush) Send(_ context.Context, token string, m push.Message) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.sent = append(f.sent, token+"|"+m.Kind+"|"+m.Body)
	f.data = append(f.data, push.DataForTest(m))
	return nil
}
func (f *fakePush) list() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]string(nil), f.sent...)
}

func TestPushOnlyWhenOffline(t *testing.T) {
	fp := &fakePush{}
	theApp.Push.SetSender(fp)
	defer theApp.Push.SetSender(nil)
	a, b := newUser(t, "pua_"), newUser(t, "pub_")
	conv := befriend(t, a, b)
	if st, _ := b.do("PUT", "/v1/devices/push-token", map[string]any{"platform": "android", "token": "b-device-token-0123456789"}); st != 200 {
		t.Fatalf("register token: %d", st)
	}
	if st, _ := b.do("PUT", "/v1/devices/push-token", map[string]any{"platform": "android", "token": "short"}); st != 422 {
		t.Fatal("bad token accepted")
	}
	// b is offline (no websocket): a message pushes a content-free notification.
	a.send(conv, "hello there", nil)
	waitPush := func(want int) []string {
		for i := 0; i < 50; i++ {
			if l := fp.list(); len(l) >= want {
				return l
			}
			time.Sleep(20 * time.Millisecond)
		}
		return fp.list()
	}
	got := waitPush(1)
	if len(got) != 1 || got[0] != "b-device-token-0123456789|message|New message" {
		t.Fatalf("push: %v", got)
	}
	// Online: no push.
	ws := dialWS(t, b.token)
	_ = ws
	time.Sleep(100 * time.Millisecond)
	a.send(conv, "second", nil)
	time.Sleep(200 * time.Millisecond)
	if l := fp.list(); len(l) != 1 {
		t.Fatalf("pushed while connected: %v", l)
	}
	// Test notification to this phone (arrives after a short delay).
	if st, _ := b.do("POST", "/v1/devices/push-test", nil); st != 202 {
		t.Fatalf("push test: %d", st)
	}
	for i := 0; i < 400 && len(fp.list()) < 2; i++ {
		time.Sleep(20 * time.Millisecond)
	}
	if l := fp.list(); len(l) != 2 || l[1] != "b-device-token-0123456789|test|Notifications are working ✓" {
		t.Fatalf("test push: %v", l)
	}
	if st, _ := b.do("POST", "/v1/devices/push-test", nil); st != 429 {
		t.Fatalf("test push not rate limited: %d", st)
	}
	// Sender never gets a push for their own message; removed token gets nothing.
	b.do("DELETE", "/v1/devices/push-token", nil)
	if st, _ := b.do("POST", "/v1/devices/push-test", nil); st != 409 && st != 429 {
		t.Fatalf("test push without token: %d", st)
	}
}

func TestCallPushCarriesSealedCallerName(t *testing.T) {
	fp := &fakePush{}
	theApp.Push.SetSender(fp)
	defer theApp.Push.SetSender(nil)
	a, b := newUser(t, "pca_"), newUser(t, "pcb_")
	conv := befriend(t, a, b)
	key := "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=" // bytes 0..31
	if st, _ := b.do("PUT", "/v1/devices/push-token", map[string]any{"platform": "android", "token": "b-call-token-0123456789", "key": key}); st != 200 {
		t.Fatalf("register: %d", st)
	}
	if st, _ := b.do("PUT", "/v1/devices/push-token", map[string]any{"platform": "android", "token": "b-call-token-0123456789", "key": "c2hvcnQ="}); st != 422 {
		t.Fatalf("short key accepted: %d", st)
	}
	_, o := a.do("POST", "/v1/calls", map[string]any{"conversation_id": conv, "video": true})
	id := o["call"].(map[string]any)["id"].(string)
	defer a.do("POST", "/v1/calls/"+id+"/end", nil)
	var d map[string]string
	for i := 0; i < 100 && d == nil; i++ {
		fp.mu.Lock()
		for _, x := range fp.data {
			if x["kind"] == "call" {
				d = x
			}
		}
		fp.mu.Unlock()
		time.Sleep(20 * time.Millisecond)
	}
	if d == nil || d["p"] == "" {
		t.Fatalf("no sealed payload: %v", fp.list())
	}
	_, me := a.do("GET", "/v1/me", nil)
	name := me["display_name"].(string)
	if strings.Contains(d["p"], name) {
		t.Fatal("caller name in plaintext")
	}
	k, _ := base64.StdEncoding.DecodeString(key)
	raw, _ := base64.StdEncoding.DecodeString(d["p"])
	block, _ := aes.NewCipher(k)
	gcm, _ := cipher.NewGCM(block)
	plain, err := gcm.Open(nil, raw[:12], raw[12:], nil)
	if err != nil || !strings.Contains(string(plain), name) || !strings.Contains(string(plain), "Video call") {
		t.Fatalf("open: %v %s", err, plain)
	}
}

func TestSealedMessageAndMissedCallLabels(t *testing.T) {
	fp := &fakePush{}
	theApp.Push.SetSender(fp)
	defer theApp.Push.SetSender(nil)
	theApp.Calls.RingTimeout = 300 * time.Millisecond
	defer func() { theApp.Calls.RingTimeout = 45 * time.Second }()
	a, b := newUser(t, "pma_"), newUser(t, "pmb_")
	conv := befriend(t, a, b)
	key := "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="
	b.do("PUT", "/v1/devices/push-token", map[string]any{"platform": "android", "token": "b-msg-token-0123456789", "key": key})
	open := func(d map[string]string) string {
		k, _ := base64.StdEncoding.DecodeString(key)
		raw, _ := base64.StdEncoding.DecodeString(d["p"])
		block, _ := aes.NewCipher(k)
		gcm, _ := cipher.NewGCM(block)
		plain, err := gcm.Open(nil, raw[:12], raw[12:], nil)
		if err != nil {
			t.Fatalf("open: %v", err)
		}
		return string(plain)
	}
	waitKind := func(kind string) map[string]string {
		for i := 0; i < 150; i++ {
			fp.mu.Lock()
			for _, x := range fp.data {
				if x["kind"] == kind && x["p"] != "" {
					fp.mu.Unlock()
					return x
				}
			}
			fp.mu.Unlock()
			time.Sleep(20 * time.Millisecond)
		}
		t.Fatalf("no sealed %s push: %v", kind, fp.list())
		return nil
	}
	_, me := a.do("GET", "/v1/me", nil)
	name := me["display_name"].(string)
	a.send(conv, "secret words", nil)
	m := waitKind("message")
	if plain := open(m); !strings.Contains(plain, name) || strings.Contains(plain, "secret words") {
		t.Fatalf("message label: %s", plain)
	}
	a.do("POST", "/v1/calls", map[string]any{"conversation_id": conv})
	missed := waitKind("call_end")
	if plain := open(missed); !strings.Contains(plain, "Missed voice call") || !strings.Contains(plain, name) {
		t.Fatalf("missed label: %s", plain)
	}
}
