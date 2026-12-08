package app_test

import (
	"encoding/base64"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestForward(t *testing.T) {
	a, b, c, x := newUser(t, "fa_"), newUser(t, "fb_"), newUser(t, "fc_"), newUser(t, "fx_")
	ab := befriend(t, a, b)
	ac := befriend(t, a, c)
	xb := befriend(t, x, b)
	_, m := b.send(ab, "lunch at 1?", nil)
	seq := itoa(int(m["seq"].(float64)))
	fwd := func(u user, src, seq, dst string) (int, map[string]any) {
		return u.do("POST", "/v1/conversations/"+src+"/messages/"+seq+"/forward", map[string]any{"to_conversation_id": dst, "client_msg_id": uuid.Must(uuid.NewV7())})
	}
	st, f := fwd(a, ab, seq, ac)
	raw, _ := base64.StdEncoding.DecodeString(f["payload"].(string))
	if st != 201 || !strings.Contains(string(raw), "lunch at 1?") || !strings.Contains(string(raw), `"fwd":true`) || f["sender_id"] != a.id {
		t.Fatalf("forward text: %d %s", st, raw)
	}
	// Photo: copied, so the new chat can see it (and the old chat's rules don't apply).
	_, att := b.upload(t, ab, "kind=image", testPNG(20, 20), nil)
	_, pm := b.sendContent(ab, map[string]any{"v": 1, "type": "image"}, map[string]any{"attachment_id": att["id"]})
	st, pf := fwd(a, ab, itoa(int(pm["seq"].(float64))), ac)
	if st != 201 || pf["attachment"] == nil || pf["attachment"].(map[string]any)["id"] == att["id"] {
		t.Fatalf("forward photo: %d %v", st, pf)
	}
	if st, _, _ := c.download(t, "/v1/attachments/"+pf["attachment"].(map[string]any)["id"].(string)); st != 200 {
		t.Fatal("recipient can't open forwarded photo")
	}
	// Can't forward from a chat you're not in, or into one.
	if st, _ := fwd(x, ab, seq, xb); st != 404 && st != 403 {
		t.Fatalf("outsider forwarded: %d", st)
	}
	if st, _ := fwd(a, ab, seq, xb); st != 404 && st != 403 {
		t.Fatalf("forwarded into a foreign chat: %d", st)
	}
	// View-once can't be forwarded.
	_, vo := b.sendContent(ab, map[string]any{"v": 1, "type": "text", "text": "secret"}, map[string]any{"view_once": true})
	if st, _ := fwd(a, ab, itoa(int(vo["seq"].(float64))), ac); st != 422 {
		t.Fatalf("view-once forwarded: %d", st)
	}
}
