package httpx

import (
	"testing"
	"time"
)

func TestRateLimiter(t *testing.T) {
	now := time.Unix(0, 0)
	l := NewRateLimiter(60, 2) // 1/s, burst 2
	l.now = func() time.Time { return now }
	if !l.Allow("k") || !l.Allow("k") {
		t.Fatal("burst should be allowed")
	}
	if l.Allow("k") {
		t.Fatal("third immediate request should be limited")
	}
	if !l.Allow("other") {
		t.Fatal("keys are independent")
	}
	now = now.Add(1100 * time.Millisecond)
	if !l.Allow("k") {
		t.Fatal("token should refill after 1s")
	}
}
