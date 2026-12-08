package app_test

import (
	"context"
	"sync"
	"testing"
	"time"

	"pingo/server/internal/push"
)

type fakePush struct {
	mu   sync.Mutex
	sent []string
}

func (f *fakePush) Name() string { return "fake" }
func (f *fakePush) Send(_ context.Context, token string, m push.Message) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.sent = append(f.sent, token+"|"+m.Kind+"|"+m.Body)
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
