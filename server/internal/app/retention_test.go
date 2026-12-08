package app_test

import (
	"testing"
	"time"

	"pingo/server/internal/conversations"
)

func TestMediaRetention(t *testing.T) {
	a, b := newUser(t, "ra_"), newUser(t, "rb_")
	conv := befriend(t, a, b)
	send := func() string {
		st, att := a.upload(t, conv, "kind=image", testPNG(64, 64), nil)
		if st != 201 {
			t.Fatalf("upload: %d", st)
		}
		id := att["id"].(string)
		if st, _ := a.sendContent(conv, map[string]any{"v": 1, "type": "image"}, map[string]any{"attachment_id": id}); st != 201 {
			t.Fatal("send")
		}
		return id
	}
	first, second := send(), send()
	theApp.Convs.SetRetention(conversations.Retention{Grace: time.Millisecond, Max: time.Hour})
	defer theApp.Convs.SetRetention(conversations.Retention{})
	time.Sleep(5 * time.Millisecond)

	// Nobody but the sender (and a preview) has it: kept.
	a.download(t, "/v1/attachments/"+first)
	b.download(t, "/v1/attachments/"+first+"/preview")
	theApp.Convs.PurgeDeliveredMedia(t.Context())
	if st, _, _ := b.download(t, "/v1/attachments/"+first); st != 200 {
		t.Fatal("media erased before the recipient downloaded it")
	}
	// That full download counts: now erased; the message stays, marked expired.
	theApp.Convs.PurgeDeliveredMedia(t.Context())
	if st, _, _ := b.download(t, "/v1/attachments/"+first); st != 404 {
		t.Fatal("delivered media still on the server")
	}
	expired := map[string]bool{}
	for _, m := range b.messages(t, conv, "after_seq=0") {
		if at, ok := m["attachment"].(map[string]any); ok {
			expired[at["id"].(string)] = at["expired"] == true
		}
	}
	if !expired[first] || expired[second] {
		t.Fatalf("expired flags: %v", expired)
	}
	// Max age: undownloaded media goes too.
	theApp.Convs.SetRetention(conversations.Retention{Grace: time.Millisecond, Max: time.Millisecond})
	theApp.Convs.PurgeDeliveredMedia(t.Context())
	if st, _, _ := b.download(t, "/v1/attachments/"+second); st != 404 {
		t.Fatal("max age not applied")
	}
}
