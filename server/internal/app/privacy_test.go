package app_test

import (
	"testing"
	"time"
)

func TestPrivacyDefaultsAndReadReceipts(t *testing.T) {
	a, b := newUser(t, "pa_"), newUser(t, "pb_")
	// New accounts start private.
	if _, me := a.do("GET", "/v1/me", nil); me["show_online"] != false || me["read_receipts"] != false {
		t.Fatalf("defaults: %v", me)
	}
	conv := befriend(t, a, b)
	wsA := dialWS(t, a.token)
	b.send(conv, "hello", nil)
	_, m := a.do("GET", "/v1/conversations/"+conv, nil)
	_ = m
	// b reads; receipts are off for both, so a never learns b's read position.
	ms := b.messages(t, conv, "after_seq=0")
	last := ms[len(ms)-1]["seq"]
	b.do("POST", "/v1/conversations/"+conv+"/read", map[string]any{"seq": last})
	if e := wsA.waitFor(700*time.Millisecond, func(e map[string]any) bool { return e["type"] == "read.update" }); e != nil {
		t.Fatalf("read receipt leaked: %v", e)
	}
	_, c := a.do("GET", "/v1/conversations/"+conv, nil)
	if memberIDs(c)[b.id]["read_seq"].(float64) != 0 {
		t.Fatal("read position visible with receipts off")
	}
	// Both turn receipts on → visible (reciprocal).
	a.do("PATCH", "/v1/me", map[string]any{"read_receipts": true})
	if _, me := b.do("PATCH", "/v1/me", map[string]any{"read_receipts": true}); me["read_receipts"] != true || me["show_online"] != false {
		t.Fatalf("toggle changed other settings: %v", me)
	}
	_, c = a.do("GET", "/v1/conversations/"+conv, nil)
	if memberIDs(c)[b.id]["read_seq"].(float64) == 0 {
		t.Fatal("read position hidden with receipts on")
	}
}
