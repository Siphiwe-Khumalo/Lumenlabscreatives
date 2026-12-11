package app_test

import (
	"testing"
	"time"
)

func convByID(t *testing.T, u user, id string) map[string]any {
	t.Helper()
	_, out := u.do("GET", "/v1/conversations", nil)
	for _, c := range out["conversations"].([]any) {
		if m := c.(map[string]any); m["id"] == id {
			return m
		}
	}
	return nil
}

// Long-press chat settings: pin (max 3), mute (no push while muted), mark unread, delete for me.
func TestChatPrefs(t *testing.T) {
	a, b, c, d, e := newUser(t, "cpa_"), newUser(t, "cpb_"), newUser(t, "cpc_"), newUser(t, "cpd_"), newUser(t, "cpe_")
	ab := befriend(t, a, b)
	ac, ad, ae := befriend(t, a, c), befriend(t, a, d), befriend(t, a, e)

	// Pin: up to three; only the pinner sees it.
	for _, id := range []string{ab, ac, ad} {
		if st, out := a.do("PUT", "/v1/conversations/"+id+"/prefs", map[string]any{"pinned": true}); st != 200 || out["pinned_at"] == nil {
			t.Fatalf("pin: %d %v", st, out)
		}
	}
	if st, _ := a.do("PUT", "/v1/conversations/"+ae+"/prefs", map[string]any{"pinned": true}); st != 422 {
		t.Fatalf("fourth pin allowed: %d", st)
	}
	if cv := convByID(t, b, ab); cv["pinned_at"] != nil {
		t.Fatal("the other member sees my pin")
	}
	a.do("PUT", "/v1/conversations/"+ad+"/prefs", map[string]any{"pinned": false})
	if cv := convByID(t, a, ad); cv["pinned_at"] != nil {
		t.Fatal("unpin did not stick")
	}

	// Mute: b mutes the chat; a's message arrives but sends no push. Unmuted: push again.
	fp := &fakePush{}
	theApp.Push.SetSender(fp)
	defer theApp.Push.SetSender(nil)
	b.do("PUT", "/v1/devices/push-token", map[string]any{"platform": "android", "token": "cp-b-device-token-0123456789"})
	if st, out := b.do("PUT", "/v1/conversations/"+ab+"/prefs", map[string]any{"mute": "8h"}); st != 200 || out["muted_until"] == nil {
		t.Fatalf("mute: %d %v", st, out)
	}
	if st, _ := b.do("PUT", "/v1/conversations/"+ab+"/prefs", map[string]any{"mute": "forever-ish"}); st != 422 {
		t.Fatalf("bad mute value accepted: %d", st)
	}
	a.send(ab, "you won't hear this", nil)
	time.Sleep(250 * time.Millisecond)
	if l := fp.list(); len(l) != 0 {
		t.Fatalf("pushed to a muted chat: %v", l)
	}
	b.do("PUT", "/v1/conversations/"+ab+"/prefs", map[string]any{"mute": "always"})
	if cv := convByID(t, b, ab); cv["muted_until"] == nil {
		t.Fatal("mute always not reported")
	}
	b.do("PUT", "/v1/conversations/"+ab+"/prefs", map[string]any{"mute": "off"})
	if cv := convByID(t, b, ab); cv["muted_until"] != nil {
		t.Fatal("unmute not reported")
	}
	a.send(ab, "now you will", nil)
	for i := 0; i < 50 && len(fp.list()) == 0; i++ {
		time.Sleep(20 * time.Millisecond)
	}
	if l := fp.list(); len(l) != 1 {
		t.Fatalf("no push after unmute: %v", l)
	}

	// Mark unread; reading clears it.
	b.do("PUT", "/v1/conversations/"+ab+"/prefs", map[string]any{"marked_unread": true})
	cv := convByID(t, b, ab)
	if cv["marked_unread"] != true {
		t.Fatal("mark unread not reported")
	}
	b.do("POST", "/v1/conversations/"+ab+"/read", map[string]any{"up_to_seq": cv["head_seq"]})
	if cv := convByID(t, b, ab); cv["marked_unread"] == true {
		t.Fatal("reading did not clear marked unread")
	}

	// Delete chat for me: gone from b's list and history; a keeps everything; a new message brings it back.
	if st, _ := b.do("POST", "/v1/conversations/"+ab+"/clear", nil); st != 204 {
		t.Fatalf("clear: %d", st)
	}
	if convByID(t, b, ab) != nil {
		t.Fatal("deleted chat still listed")
	}
	if st, out := b.do("GET", "/v1/conversations/"+ab+"/messages?after_seq=0", nil); st != 200 || len(out["messages"].([]any)) != 0 {
		t.Fatalf("history not cleared for b: %d %v", st, out)
	}
	if _, out := a.do("GET", "/v1/conversations/"+ab+"/messages?after_seq=0", nil); len(out["messages"].([]any)) == 0 {
		t.Fatal("a lost their history")
	}
	a.send(ab, "you there?", nil)
	cv = convByID(t, b, ab)
	if cv == nil || cv["unread_count"].(float64) != 1 {
		t.Fatalf("chat did not come back with the new message: %v", cv)
	}
	if _, out := b.do("GET", "/v1/conversations/"+ab+"/messages?after_seq=0", nil); len(out["messages"].([]any)) != 1 {
		t.Fatalf("b should see only the new message: %v", out)
	}
	// Strangers can't touch it.
	if st, _ := c.do("PUT", "/v1/conversations/"+ab+"/prefs", map[string]any{"pinned": true}); st != 404 {
		t.Fatalf("non-member changed prefs: %d", st)
	}
}
