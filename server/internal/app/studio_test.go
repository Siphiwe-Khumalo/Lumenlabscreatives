package app_test

import (
	"bytes"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"testing"

	"github.com/google/uuid"
)

func studioUpload(t *testing.T, u user, kind string, data []byte) map[string]any {
	t.Helper()
	req, _ := http.NewRequest("POST", server.URL+"/v1/attachments?purpose=studio&kind="+kind, bytes.NewReader(data))
	req.Header.Set("Authorization", "Bearer "+u.token)
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	out := decodeJSON(res)
	if res.StatusCode != 201 {
		t.Fatalf("studio upload: %d %v", res.StatusCode, out)
	}
	return out
}

func TestStudioStickersPacksAndSharing(t *testing.T) {
	a, b, outsider := newUser(t, "sa_"), newUser(t, "sb_"), newUser(t, "sx_")
	conv := befriend(t, a, b)

	// Still sticker (transparent PNG) -> library item.
	att := studioUpload(t, a, "image", testPNG(256, 256))
	if st, _, _ := b.download(t, "/v1/attachments/"+att["id"].(string)); st != 404 {
		t.Fatal("private studio media visible to others")
	}
	st, it := a.do("POST", "/v1/studio/items", map[string]any{"kind": "sticker", "name": "Wave", "attachment_id": att["id"]})
	if st != 201 || it["kind"] != "sticker" || it["attachment"] == nil {
		t.Fatalf("create sticker: %d %v", st, it)
	}
	sticker := it["id"].(string)
	if st, _ := b.do("POST", "/v1/studio/items", map[string]any{"kind": "sticker", "attachment_id": att["id"]}); st != 404 {
		t.Fatalf("used someone else's upload: %d", st)
	}
	// Theme validation.
	if st, _ := a.do("POST", "/v1/studio/items", map[string]any{"kind": "theme", "name": "x", "data": map[string]any{"bubble": "red"}}); st != 422 {
		t.Fatal("bad theme accepted")
	}
	st, th := a.do("POST", "/v1/studio/items", map[string]any{"kind": "theme", "name": "Dusk", "data": map[string]any{"bubble": "#334455", "canvas": "#f0eee9"}})
	if st != 201 {
		t.Fatalf("theme: %d %v", st, th)
	}

	// Pack: create, add, icon, rename.
	st, pk := a.do("POST", "/v1/studio/packs", map[string]any{"name": "Hello pack"})
	if st != 201 {
		t.Fatalf("pack: %d %v", st, pk)
	}
	pack := pk["id"].(string)
	if st, _ := a.do("PUT", "/v1/studio/packs/"+pack+"/items/"+sticker, nil); st != 204 {
		t.Fatal("add to pack")
	}
	if st, _ := a.do("PUT", "/v1/studio/packs/"+pack+"/items/"+th["id"].(string), nil); st != 422 {
		t.Fatal("theme added to a sticker pack")
	}
	if st, _ := a.do("PATCH", "/v1/studio/packs/"+pack, map[string]any{"name": "Hellos", "icon_item_id": sticker}); st != 204 {
		t.Fatal("rename/icon")
	}
	if st, _ := b.do("PATCH", "/v1/studio/packs/"+pack, map[string]any{"name": "mine"}); st != 404 {
		t.Fatal("renamed someone else's pack")
	}

	// Send the sticker: copied into the conversation, b can download it, favourite/recent tracked.
	st, msg := a.do("POST", "/v1/studio/send", map[string]any{"conversation_id": conv, "item_id": sticker, "client_msg_id": uuid.Must(uuid.NewV7())})
	if st != 201 || msg["attachment"] == nil {
		t.Fatalf("send sticker: %d %v", st, msg)
	}
	sentAtt := msg["attachment"].(map[string]any)["id"].(string)
	if st, _, _ := b.download(t, "/v1/attachments/"+sentAtt); st != 200 {
		t.Fatal("recipient can't load sticker")
	}
	if st, _, _ := outsider.download(t, "/v1/attachments/"+sentAtt); st != 404 {
		t.Fatal("outsider loaded sticker")
	}
	ms := b.messages(t, conv, "after_seq=0")
	if last := ms[len(ms)-1]; last["seq"] == nil {
		t.Fatal("no message")
	}
	a.do("PATCH", "/v1/studio/items/"+sticker, map[string]any{"favourite": true})
	_, lib := a.do("GET", "/v1/studio", nil)
	found := false
	for _, x := range lib["items"].([]any) {
		m := x.(map[string]any)
		if m["id"] == sticker {
			found = m["favourite"] == true && m["last_used_at"] != nil
		}
	}
	if !found {
		t.Fatal("favourite/recent not recorded")
	}

	// Share the pack: b previews (incl. media) and saves a copy; outsider can't.
	st, sm := a.do("POST", "/v1/studio/share", map[string]any{"conversation_id": conv, "client_msg_id": uuid.Must(uuid.NewV7()), "pack_id": pack})
	if st != 201 {
		t.Fatalf("share: %d %v", st, sm)
	}
	_, shared := b.do("GET", "/v1/studio/shared", nil)
	list := shared["shares"].([]any)
	if len(list) != 1 {
		t.Fatalf("shared list: %v", shared)
	}
	pv := list[0].(map[string]any)
	shareID := pv["id"].(string)
	if pv["kind"] != "pack" || pv["name"] != "Hellos" || len(pv["items"].([]any)) != 1 {
		t.Fatalf("preview: %v", pv)
	}
	if st, _, _ := b.download(t, "/v1/attachments/"+att["id"].(string)); st != 200 {
		t.Fatal("shared pack media not previewable")
	}
	if st, _ := outsider.do("GET", "/v1/studio/shares/"+shareID, nil); st != 404 {
		t.Fatal("outsider previewed share")
	}
	if st, _, _ := outsider.download(t, "/v1/attachments/"+att["id"].(string)); st != 404 {
		t.Fatal("outsider loaded shared media")
	}
	if st, sv := b.do("POST", "/v1/studio/shares/"+shareID+"/save", nil); st != 201 || sv["saved"] != true {
		t.Fatalf("save: %d %v", st, sv)
	}
	if st, _ := b.do("POST", "/v1/studio/shares/"+shareID+"/save", nil); st != 409 {
		t.Fatal("saved twice")
	}
	_, blib := b.do("GET", "/v1/studio", nil)
	if len(blib["packs"].([]any)) != 1 || len(blib["items"].([]any)) != 1 {
		t.Fatalf("b library: %v", blib)
	}
	// b's copy survives a deleting the original.
	a.do("DELETE", "/v1/studio/packs/"+pack, nil)
	a.do("DELETE", "/v1/studio/items/"+sticker, nil)
	bItem := blib["items"].([]any)[0].(map[string]any)
	if st, _, _ := b.download(t, "/v1/attachments/"+bItem["attachment"].(map[string]any)["id"].(string)); st != 200 {
		t.Fatal("saved copy lost")
	}

	// GIF search without a provider key is reported, not faked.
	if st, _ := a.do("GET", "/v1/gifs/search?q=cat", nil); st != 501 {
		t.Fatalf("gif search without provider: %d", st)
	}
}

func TestStudioVideoStickerWithSoundAndGIF(t *testing.T) {
	ff, err := exec.LookPath("ffmpeg")
	if err != nil {
		t.Skip("ffmpeg not installed")
	}
	dir := t.TempDir()
	in := filepath.Join(dir, "src.mp4")
	silent := filepath.Join(dir, "silent.mp4")
	if out, err := exec.Command(ff, "-v", "error", "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=4", "-f", "lavfi", "-i", "sine=frequency=440:duration=4",
		"-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", "-y", in).CombinedOutput(); err != nil {
		t.Skipf("cannot make test video: %v %s", err, out)
	}
	exec.Command(ff, "-v", "error", "-f", "lavfi", "-i", "testsrc2=size=320x240:rate=30:duration=2", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-y", silent).Run()
	data, _ := os.ReadFile(in)
	a, b := newUser(t, "va_"), newUser(t, "vb_")
	conv := befriend(t, a, b)
	src := studioUpload(t, a, "video", data)

	if st, _ := a.do("POST", "/v1/studio/clips", map[string]any{"attachment_id": src["id"], "start_ms": 0, "end_ms": 9000, "format": "sticker"}); st != 422 {
		t.Fatal("over-long clip accepted")
	}
	st, it := a.do("POST", "/v1/studio/clips", map[string]any{"attachment_id": src["id"], "start_ms": 500, "end_ms": 2500, "volume": 0.8, "format": "sticker", "name": "Beep"})
	if st != 201 {
		t.Fatalf("clip: %d %v", st, it)
	}
	if d := it["data"].(map[string]any); d["sound"] != true || d["animated"] != true {
		t.Fatalf("sound sticker lost its audio flag: %v", d)
	}
	attm := it["attachment"].(map[string]any)
	if attm["kind"] != "video" || attm["mime"] != "video/mp4" {
		t.Fatalf("clip media: %v", attm)
	}
	// Really has an audio stream.
	_, _, body := a.download(t, "/v1/attachments/"+attm["id"].(string))
	clip := filepath.Join(dir, "clip.mp4")
	os.WriteFile(clip, body, 0o600)
	if err := exec.Command(ff, "-v", "error", "-i", clip, "-map", "0:a:0", "-t", "0.1", "-f", "null", "-").Run(); err != nil {
		t.Fatal("clip has no audio stream")
	}
	// Muted clip and a silent source are honestly flagged as having no sound.
	_, muted := a.do("POST", "/v1/studio/clips", map[string]any{"attachment_id": src["id"], "start_ms": 0, "end_ms": 1000, "volume": 0, "format": "sticker"})
	if muted["data"].(map[string]any)["sound"] != false {
		t.Fatal("muted clip claims sound")
	}
	sdata, _ := os.ReadFile(silent)
	ssrc := studioUpload(t, a, "video", sdata)
	_, sil := a.do("POST", "/v1/studio/clips", map[string]any{"attachment_id": ssrc["id"], "start_ms": 0, "end_ms": 1500, "format": "sticker"})
	if sil["data"].(map[string]any)["sound"] != false {
		t.Fatalf("silent source claims sound: %v", sil)
	}

	// Send it: the message carries sound=true and b can play it.
	st, msg := a.do("POST", "/v1/studio/send", map[string]any{"conversation_id": conv, "item_id": it["id"], "client_msg_id": uuid.Must(uuid.NewV7())})
	if st != 201 {
		t.Fatalf("send: %d %v", st, msg)
	}
	if st, _, _ := b.download(t, "/v1/attachments/"+msg["attachment"].(map[string]any)["id"].(string)); st != 200 {
		t.Fatal("recipient can't play video sticker")
	}

	// GIF from a video segment.
	st, g := a.do("POST", "/v1/studio/clips", map[string]any{"attachment_id": src["id"], "start_ms": 0, "end_ms": 1500, "format": "gif"})
	if st != 201 || g["kind"] != "gif" || g["attachment"].(map[string]any)["mime"] != "image/gif" {
		t.Fatalf("gif: %d %v", st, g)
	}
	// Own GIF import.
	_, _, gb := a.download(t, "/v1/attachments/"+g["attachment"].(map[string]any)["id"].(string))
	own := studioUpload(t, a, "image", gb)
	if st, x := a.do("POST", "/v1/studio/items", map[string]any{"kind": "gif", "attachment_id": own["id"]}); st != 201 {
		t.Fatalf("import own gif: %d %v", st, x)
	}
	if st, _ := a.do("POST", "/v1/studio/items", map[string]any{"kind": "gif", "attachment_id": studioUpload(t, a, "image", testPNG(10, 10))["id"]}); st != 422 {
		t.Fatal("PNG accepted as GIF")
	}
}
