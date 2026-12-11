package app_test

import (
	"context"
	"testing"
	"time"
)

// Status privacy: a Close friends list. Only people on it see those statuses (marked 💜).
func TestStatusCloseFriends(t *testing.T) {
	a, b, c, stranger := newUser(t, "cfa_"), newUser(t, "cfb_"), newUser(t, "cfc_"), newUser(t, "cfx_")
	befriend(t, a, b)
	befriend(t, a, c)

	if st, _ := a.do("PUT", "/v1/status-settings", map[string]any{"close": []string{stranger.id}}); st != 422 {
		t.Fatalf("non-contact accepted in close friends: %d", st)
	}
	st, set := a.do("PUT", "/v1/status-settings", map[string]any{"close": []string{b.id}, "default_audience": "close"})
	if st != 200 || set["default_audience"] != "close" || len(set["close"].([]any)) != 1 {
		t.Fatalf("settings: %d %v", st, set)
	}
	// Default audience (close) is used when the post doesn't say.
	_, s1 := postStatus(t, a, map[string]any{"kind": "text", "body": "for my people 💜"})
	if s1["audience"] != "close" {
		t.Fatalf("default audience not applied: %v", s1)
	}
	id := s1["id"].(string)
	bIDs, bGroups := feedIDs(t, b)
	if !bIDs[id] {
		t.Fatal("close friend does not see the status")
	}
	for _, g := range bGroups {
		for _, x := range g["statuses"].([]any) {
			if m := x.(map[string]any); m["id"] == id && m["close_friends"] != true {
				t.Fatal("close-friends status not marked for the viewer")
			}
		}
	}
	if cIDs, _ := feedIDs(t, c); cIDs[id] {
		t.Fatal("a contact outside close friends sees the status")
	}
	// An explicit audience still overrides the default.
	_, s2 := postStatus(t, a, map[string]any{"kind": "text", "body": "everyone", "audience": "contacts"})
	if cIDs, _ := feedIDs(t, c); !cIDs[s2["id"].(string)] {
		t.Fatal("explicit contacts audience ignored")
	}
}

// "Drop later": a scheduled status is invisible to others until its time; then it appears
// and its 24 hours start from the drop.
func TestStatusDropLater(t *testing.T) {
	a, b := newUser(t, "dla_"), newUser(t, "dlb_")
	befriend(t, a, b)
	for _, bad := range []string{time.Now().Add(10 * time.Second).UTC().Format(time.RFC3339), time.Now().Add(8 * 24 * time.Hour).UTC().Format(time.RFC3339)} {
		if st, _ := postStatus(t, a, map[string]any{"kind": "text", "body": "x", "publish_at": bad}); st != 422 {
			t.Fatalf("publish_at %s accepted: %d", bad, st)
		}
	}
	at := time.Now().Add(2 * time.Hour).UTC().Truncate(time.Second)
	st, s := postStatus(t, a, map[string]any{"kind": "text", "body": "Happy birthday at midnight 🎂", "publish_at": at.Format(time.RFC3339)})
	if st != 201 || s["scheduled"] != true {
		t.Fatalf("scheduled post: %d %v", st, s)
	}
	id := s["id"].(string)
	if exp, _ := time.Parse(time.RFC3339Nano, s["expires_at"].(string)); !exp.Equal(at.Add(24 * time.Hour)) {
		t.Fatalf("24 hours should start at the drop: expires %v", exp)
	}
	if ids, _ := feedIDs(t, b); ids[id] {
		t.Fatal("scheduled status visible before it drops")
	}
	if ids, _ := feedIDs(t, a); !ids[id] {
		t.Fatal("author can't see their scheduled status")
	}
	// Time passes: it drops.
	if _, err := testPool.Exec(context.Background(), `UPDATE statuses SET created_at = now() - interval '1 minute', expires_at = now() + interval '23 hours' WHERE id = $1`, id); err != nil {
		t.Fatal(err)
	}
	if ids, _ := feedIDs(t, b); !ids[id] {
		t.Fatal("status not visible after it dropped")
	}
}
