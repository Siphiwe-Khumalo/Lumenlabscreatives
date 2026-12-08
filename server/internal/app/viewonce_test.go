package app_test

import (
	"encoding/base64"
	"strings"
	"testing"
	"time"
)

func TestViewOnce(t *testing.T) {
	a, b, c := newUser(t, "voa_"), newUser(t, "vob_"), newUser(t, "voc_")
	conv := befriend(t, a, b)
	wsA := dialWS(t, a.token)

	// Text view-once: hidden in history and realtime, opened once by the recipient.
	st, m := a.sendContent(conv, map[string]any{"v": 1, "type": "text", "text": "secret plan"}, map[string]any{"view_once": true})
	if st != 201 || m["view_once"] != true || m["view_once_kind"] != "text" {
		t.Fatalf("send: %d %v", st, m)
	}
	seq := itoa(int(m["seq"].(float64)))
	for _, x := range b.messages(t, conv, "after_seq=0") {
		raw, _ := base64.StdEncoding.DecodeString(x["payload"].(string))
		if strings.Contains(string(raw), "secret plan") {
			t.Fatal("view-once text leaked in history")
		}
	}
	if st, _ := a.do("POST", "/v1/conversations/"+conv+"/messages/"+seq+"/open", nil); st != 403 {
		t.Fatalf("sender reopened: %d", st)
	}
	if st, _ := c.do("POST", "/v1/conversations/"+conv+"/messages/"+seq+"/open", nil); st != 404 && st != 403 {
		t.Fatalf("outsider opened: %d", st)
	}
	st, o := b.do("POST", "/v1/conversations/"+conv+"/messages/"+seq+"/open", nil)
	raw, _ := base64.StdEncoding.DecodeString(o["payload"].(string))
	if st != 200 || !strings.Contains(string(raw), "secret plan") {
		t.Fatalf("open: %d %v", st, o)
	}
	if st, _ := b.do("POST", "/v1/conversations/"+conv+"/messages/"+seq+"/open", nil); st != 410 {
		t.Fatalf("opened twice: %d", st)
	}
	if wsA.waitFor(3*time.Second, func(e map[string]any) bool { return e["type"] == "message.opened" }) == nil {
		t.Fatal("sender not told it was opened")
	}
	for _, x := range a.messages(t, conv, "after_seq=0") {
		if x["seq"] == m["seq"] && x["opened"] != true {
			t.Fatalf("sender doesn't see opened: %v", x)
		}
	}
	// No replies to, no edits of, no search hits for view-once messages.
	if st, _ := b.sendContent(conv, map[string]any{"v": 1, "type": "text", "text": "re"}, map[string]any{"reply_to_seq": m["seq"]}); st != 422 {
		t.Fatalf("reply to view-once: %d", st)
	}
	if st, _ := a.do("GET", "/v1/conversations/"+conv+"/search?q=secret", nil); st == 200 {
		_, r := a.do("GET", "/v1/conversations/"+conv+"/search?q=secret", nil)
		if ms, _ := r["messages"].([]any); len(ms) > 0 {
			t.Fatal("view-once text is searchable")
		}
	}

	// Photo view-once: media only right after opening, never for the sender.
	up, att := a.upload(t, conv, "kind=image", testPNG(32, 32), nil)
	if up != 201 {
		t.Fatal("upload")
	}
	_, pm := a.sendContent(conv, map[string]any{"v": 1, "type": "image"}, map[string]any{"attachment_id": att["id"], "view_once": true})
	pseq := itoa(int(pm["seq"].(float64)))
	if st, _, _ := b.download(t, "/v1/attachments/"+att["id"].(string)); st != 404 {
		t.Fatal("view-once photo downloadable before opening")
	}
	b.do("POST", "/v1/conversations/"+conv+"/messages/"+pseq+"/open", nil)
	if st, _, _ := b.download(t, "/v1/attachments/"+att["id"].(string)); st != 200 {
		t.Fatal("view-once photo not downloadable right after opening")
	}
	if st, _, _ := a.download(t, "/v1/attachments/"+att["id"].(string)); st != 404 {
		t.Fatal("sender can re-view view-once photo")
	}
	if st, _ := a.do("PATCH", "/v1/conversations/"+conv+"/messages/"+seq, map[string]any{"envelope": "plain-v0", "payload": base64.StdEncoding.EncodeToString([]byte(`{"v":1,"type":"text","text":"x"}`))}); st != 422 {
		t.Fatalf("edit view-once: %d", st)
	}
	// Sticker can't be view-once.
	if st, _ := a.sendContent(conv, map[string]any{"v": 1, "type": "pack", "text": "x"}, map[string]any{"view_once": true}); st != 422 {
		t.Fatalf("unsupported view-once type: %d", st)
	}
	// Purge after everyone opened (window elapsed → simulated by max-age path not needed here).
	if n, err := theApp.Convs.PurgeViewOnce(t.Context()); err != nil || n != 0 {
		t.Fatalf("purged inside the viewing window: %d %v", n, err)
	}
}
