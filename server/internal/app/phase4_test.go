package app_test

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"image"
	"image/jpeg"
	"math/rand"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"testing"
	"time"

	"github.com/google/uuid"
)

// befriend creates an accepted one-to-one chat between a and b (they become "contacts").
func befriend(t *testing.T, a, b user) string {
	t.Helper()
	_, conv := a.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": b.name})
	id := conv["id"].(string)
	if st, out := a.send(id, "hi", nil); st != 201 {
		t.Fatalf("send: %d %v", st, out)
	}
	if st, out := b.do("POST", "/v1/conversations/"+id+"/accept", nil); st != 200 {
		t.Fatalf("accept: %d %v", st, out)
	}
	return id
}

func postStatus(t *testing.T, u user, body map[string]any) (int, map[string]any) {
	t.Helper()
	if body["client_id"] == nil {
		body["client_id"] = uuid.Must(uuid.NewV7()).String()
	}
	return u.do("POST", "/v1/status", body)
}

// feedIDs returns the ids of every status in u's feed, plus the author groups.
func feedIDs(t *testing.T, u user) (map[string]bool, []map[string]any) {
	t.Helper()
	st, out := u.do("GET", "/v1/status", nil)
	if st != 200 {
		t.Fatalf("feed: %d %v", st, out)
	}
	ids := map[string]bool{}
	var groups []map[string]any
	for _, g := range out["groups"].([]any) {
		gm := g.(map[string]any)
		groups = append(groups, gm)
		for _, s := range gm["statuses"].([]any) {
			ids[s.(map[string]any)["id"].(string)] = true
		}
	}
	return ids, groups
}

func TestStatusAudiences(t *testing.T) {
	a, b, c, stranger := newUser(t, "sa_"), newUser(t, "sb_"), newUser(t, "sc_"), newUser(t, "sx_")
	befriend(t, a, b)
	befriend(t, c, a)
	ws := dialWS(t, b.token)

	// Default audience: all contacts.
	st, s1 := postStatus(t, a, map[string]any{"kind": "text", "body": "Good morning ☀️", "background": 3})
	if st != 201 || s1["audience"] != "contacts" || s1["kind"] != "text" {
		t.Fatalf("post: %d %v", st, s1)
	}
	id1 := s1["id"].(string)
	ws.waitFor(3*time.Second, func(e map[string]any) bool { return e["type"] == "status.new" && e["status_id"] == id1 })
	for who, u := range map[string]user{"b": b, "c": c} {
		if ids, _ := feedIDs(t, u); !ids[id1] {
			t.Fatalf("contact %s does not see the status", who)
		}
	}
	if ids, _ := feedIDs(t, stranger); ids[id1] {
		t.Fatal("non-contact sees a contacts-only status")
	}
	if st, g := stranger.do("GET", "/v1/status-users/"+a.id, nil); st != 200 || len(g["statuses"].([]any)) != 0 {
		t.Fatalf("non-contact can read a contacts-only status via the profile: %d %v", st, g)
	}
	// Idempotent posting.
	if _, again := postStatus(t, a, map[string]any{"client_id": s1["client_id"], "kind": "text", "body": "dup"}); again != nil && again["id"] != nil && again["id"] != id1 {
		t.Log("note: client_id not echoed; checking by repeating with same id")
	}
	cid := uuid.Must(uuid.NewV7()).String()
	_, x1 := postStatus(t, a, map[string]any{"client_id": cid, "kind": "text", "body": "once"})
	_, x2 := postStatus(t, a, map[string]any{"client_id": cid, "kind": "text", "body": "once"})
	if x1["id"] != x2["id"] {
		t.Fatal("repeating a post with the same client_id created a second status")
	}

	// "My contacts except…" and "Only share with…".
	if st, out := a.do("PUT", "/v1/status-settings", map[string]any{"except": []string{c.id}, "only": []string{c.id}}); st != 200 {
		t.Fatalf("settings: %d %v", st, out)
	}
	_, s2 := postStatus(t, a, map[string]any{"kind": "text", "body": "not for c", "audience": "except"})
	_, s3 := postStatus(t, a, map[string]any{"kind": "text", "body": "only c", "audience": "only"})
	bIDs, _ := feedIDs(t, b)
	cIDs, _ := feedIDs(t, c)
	if !bIDs[s2["id"].(string)] || cIDs[s2["id"].(string)] {
		t.Fatal("'except' audience wrong")
	}
	if bIDs[s3["id"].(string)] || !cIDs[s3["id"].(string)] {
		t.Fatal("'only' audience wrong")
	}
	// Lists may only contain contacts.
	if st, _ := a.do("PUT", "/v1/status-settings", map[string]any{"only": []string{stranger.id}}); st != 422 {
		t.Fatalf("non-contact accepted in a list: %d", st)
	}
	// Default audience from settings.
	a.do("PUT", "/v1/status-settings", map[string]any{"default_audience": "except"})
	if _, s := postStatus(t, a, map[string]any{"kind": "text", "body": "uses default"}); s["audience"] != "except" {
		t.Fatalf("default audience ignored: %v", s["audience"])
	}

	// Public: contacts see it in their list; others only on the profile, never in their list.
	_, s4 := postStatus(t, a, map[string]any{"kind": "text", "body": "hello world", "audience": "public"})
	if ids, _ := feedIDs(t, stranger); ids[s4["id"].(string)] {
		t.Fatal("public status pushed into a non-contact's list (no discovery feed)")
	}
	_, g := stranger.do("GET", "/v1/status-users/"+a.id, nil)
	if n := len(g["statuses"].([]any)); n != 1 {
		t.Fatalf("profile should show exactly the public status, got %d", n)
	}
	if ids, _ := feedIDs(t, b); !ids[s4["id"].(string)] {
		t.Fatal("contact does not see public status")
	}

	// Validation.
	for _, bad := range []map[string]any{
		{"kind": "text", "body": "  "},
		{"kind": "image"},
		{"kind": "text", "body": "x", "audience": "everyone-on-earth"},
		{"kind": "text", "body": "x", "background": 99},
	} {
		if st, _ := postStatus(t, a, bad); st != 422 {
			t.Fatalf("invalid status accepted: %v → %d", bad, st)
		}
	}
}

func TestStatusViewsReactionsMuteDelete(t *testing.T) {
	a, b, c := newUser(t, "va_"), newUser(t, "vb_"), newUser(t, "vc_")
	befriend(t, a, b)
	befriend(t, a, c)
	_, s := postStatus(t, a, map[string]any{"kind": "text", "body": "Rate my braai 🔥"})
	id := s["id"].(string)
	wsA := dialWS(t, a.token)

	if st, _ := b.do("POST", "/v1/status/"+id+"/view", nil); st != 204 {
		t.Fatalf("view: %d", st)
	}
	wsA.waitFor(3*time.Second, func(e map[string]any) bool { return e["type"] == "status.viewed" && e["viewer_id"] == b.id })
	if st, _ := c.do("POST", "/v1/status/"+id+"/view", map[string]any{"reaction": "😍"}); st != 204 {
		t.Fatalf("react: %d", st)
	}
	if st, _ := c.do("POST", "/v1/status/"+id+"/view", map[string]any{"reaction": "not an emoji"}); st != 422 {
		t.Fatalf("bad reaction accepted: %d", st)
	}
	a.do("POST", "/v1/status/"+id+"/view", nil) // author's own view is not recorded

	st, vs := a.do("GET", "/v1/status/"+id+"/viewers", nil)
	viewers := vs["viewers"].([]any)
	if st != 200 || len(viewers) != 2 {
		t.Fatalf("viewers: %d %v", st, vs)
	}
	got := map[string]any{}
	for _, v := range viewers {
		vm := v.(map[string]any)
		got[vm["user"].(map[string]any)["id"].(string)] = vm["reaction"]
	}
	if got[c.id] != "😍" || got[b.id] != nil {
		t.Fatalf("viewer reactions wrong: %v", got)
	}
	if st, _ := b.do("GET", "/v1/status/"+id+"/viewers", nil); st != 404 {
		t.Fatalf("non-author read the viewer list: %d", st)
	}
	_, groups := feedIDs(t, a)
	mine := groups[0]["statuses"].([]any)[0].(map[string]any)
	if groups[0]["author"].(map[string]any)["id"] != a.id || mine["view_count"].(float64) != 2 {
		t.Fatalf("author's own group/view count wrong: %v", groups[0])
	}
	_, bGroups := feedIDs(t, b)
	if bs := bGroups[0]["statuses"].([]any)[0].(map[string]any); bs["viewed"] != true || bs["view_count"] != nil || bs["audience"] != nil {
		t.Fatalf("viewer sees author-only fields or wrong viewed flag: %v", bs)
	}

	// Mute: hidden at the bottom, still available; invisible to the author.
	if st, _ := b.do("PUT", "/v1/status-mutes/"+a.id, nil); st != 204 {
		t.Fatalf("mute: %d", st)
	}
	_, bGroups = feedIDs(t, b)
	if bGroups[len(bGroups)-1]["muted"] != true {
		t.Fatal("muted author not marked/sorted last")
	}
	b.do("DELETE", "/v1/status-mutes/"+a.id, nil)
	if _, bGroups = feedIDs(t, b); bGroups[0]["muted"] == true {
		t.Fatal("unmute failed")
	}

	// Delete: gone for everyone, live.
	wsB := dialWS(t, b.token)
	if st, _ := c.do("DELETE", "/v1/status/"+id, nil); st != 404 {
		t.Fatalf("non-author deleted a status: %d", st)
	}
	if st, _ := a.do("DELETE", "/v1/status/"+id, nil); st != 204 {
		t.Fatalf("delete: %d", st)
	}
	wsB.waitFor(3*time.Second, func(e map[string]any) bool { return e["type"] == "status.deleted" && e["status_id"] == id })
	if ids, _ := feedIDs(t, b); ids[id] {
		t.Fatal("deleted status still visible")
	}
	if st, _ := b.do("POST", "/v1/status/"+id+"/view", nil); st != 404 {
		t.Fatalf("viewing a deleted status: %d", st)
	}
}

// statusUploadPurpose uploads conversation-less media (status, profile, community).
func statusUploadPurpose(t *testing.T, u user, purpose string, data []byte) (int, map[string]any) {
	t.Helper()
	req, _ := http.NewRequest("POST", server.URL+"/v1/attachments?kind=image&purpose="+purpose, bytes.NewReader(data))
	req.Header.Set("Authorization", "Bearer "+u.token)
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	return res.StatusCode, decodeJSON(res)
}

// statusUpload uploads status media in one request.
func statusUpload(t *testing.T, u user, query string, data []byte) (int, map[string]any) {
	t.Helper()
	req, _ := http.NewRequest("POST", server.URL+"/v1/attachments?purpose=status&"+query, bytes.NewReader(data))
	req.Header.Set("Authorization", "Bearer "+u.token)
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	return res.StatusCode, decodeJSON(res)
}

func TestStatusMediaAccessAndExpiry(t *testing.T) {
	a, b, c, outsider := newUser(t, "ma_"), newUser(t, "mb_"), newUser(t, "mc_"), newUser(t, "mx_")
	befriend(t, a, b)
	befriend(t, a, c)
	st, att := statusUpload(t, a, "kind=image", testPNG(300, 200))
	if st != 201 {
		t.Fatalf("status upload: %d %v", st, att)
	}
	attID := att["id"].(string)
	if st, _, _ := b.download(t, "/v1/attachments/"+attID); st != 404 {
		t.Fatal("unposted status media visible to a contact")
	}
	a.do("PUT", "/v1/status-settings", map[string]any{"only": []string{b.id}})
	st, s := postStatus(t, a, map[string]any{"kind": "image", "attachment_id": attID, "body": "caption", "audience": "only"})
	if st != 201 || s["attachment"] == nil {
		t.Fatalf("image status: %d %v", st, s)
	}
	if st, _, _ := b.download(t, "/v1/attachments/"+attID); st != 200 {
		t.Fatalf("audience member cannot load media: %d", st)
	}
	for who, u := range map[string]user{"c (contact, not in audience)": c, "outsider": outsider} {
		if st, _, _ := u.download(t, "/v1/attachments/"+attID); st != 404 {
			t.Fatalf("%s loaded status media: %d", who, st)
		}
	}
	// The same upload cannot be reused for a second status.
	if st, _ := postStatus(t, a, map[string]any{"kind": "image", "attachment_id": attID}); st != 422 {
		t.Fatalf("attachment reused: %d", st)
	}

	// Expiry: invisible the moment it expires; purged (incl. media) by maintenance.
	id := s["id"].(string)
	if _, err := testPool.Exec(context.Background(), `UPDATE statuses SET created_at = now() - interval '25 hours', expires_at = now() - interval '1 hour' WHERE id = $1`, id); err != nil {
		t.Fatal(err)
	}
	if ids, _ := feedIDs(t, b); ids[id] {
		t.Fatal("expired status still in feed")
	}
	if st, _, _ := b.download(t, "/v1/attachments/"+attID); st != 404 {
		t.Fatal("expired status media still downloadable")
	}
	if _, err := theApp.Stories.PurgeExpired(context.Background()); err != nil {
		t.Fatal(err)
	}
	var n int
	_ = testPool.QueryRow(context.Background(), `SELECT count(*) FROM statuses WHERE id = $1`, id).Scan(&n)
	var deleted bool
	_ = testPool.QueryRow(context.Background(), `SELECT deleted_at IS NOT NULL FROM attachments WHERE id = $1`, attID).Scan(&deleted)
	if n != 0 || !deleted {
		t.Fatalf("purge left data behind: statuses=%d attachmentDeleted=%v", n, deleted)
	}
	if st, _, _ := a.download(t, "/v1/attachments/"+attID); st != 404 {
		t.Fatal("purged media still on disk for the author")
	}
}

// bigJPEGWithLocation is a noisy photo larger than HD with a location canary in EXIF.
func bigJPEGWithLocation(w, h int) ([]byte, image.Image) {
	r := rand.New(rand.NewSource(1))
	img := image.NewNRGBA(image.Rect(0, 0, w, h))
	for i := range img.Pix {
		img.Pix[i] = byte(r.Intn(256))
	}
	for i := 3; i < len(img.Pix); i += 4 {
		img.Pix[i] = 255
	}
	var buf bytes.Buffer
	_ = jpeg.Encode(&buf, img, &jpeg.Options{Quality: 90})
	src := buf.Bytes()
	payload := append([]byte("Exif\x00\x00MM\x00*\x00\x00\x00\x08\x00\x00\x00\x00\x00\x00"), []byte(locationCanary)...)
	seg := []byte{0xFF, 0xE1, 0, 0}
	binary.BigEndian.PutUint16(seg[2:], uint16(len(payload)+2))
	out := append(append(append([]byte{}, src[:2]...), append(seg, payload...)...), src[2:]...)
	dec, _ := jpeg.Decode(bytes.NewReader(out))
	return out, dec
}

const locationCanary = "GPS-CANARY-33.9249S-18.4241E"

func pixelsEqual(a, b image.Image) bool {
	if a.Bounds() != b.Bounds() {
		return false
	}
	for y := a.Bounds().Min.Y; y < a.Bounds().Max.Y; y++ {
		for x := a.Bounds().Min.X; x < a.Bounds().Max.X; x++ {
			if a.At(x, y) != b.At(x, y) {
				return false
			}
		}
	}
	return true
}

func TestOriginalQualityAndResumableUpload(t *testing.T) {
	a, b := newUser(t, "qa_"), newUser(t, "qb_")
	conv := befriend(t, a, b)
	data, srcImg := bigJPEGWithLocation(4500, 300) // wider than HD (4096)

	// --- resumable session, interrupted and resumed ---
	st, sess := a.do("POST", "/v1/uploads", map[string]any{"conversation_id": conv, "kind": "image", "quality": "original", "size_bytes": len(data)})
	if st != 201 {
		t.Fatalf("create session: %d %v", st, sess)
	}
	sid := sess["id"].(string)
	put := func(offset int, chunk []byte) (int, map[string]any) {
		req, _ := http.NewRequest("PUT", server.URL+"/v1/uploads/"+sid, bytes.NewReader(chunk))
		req.Header.Set("Authorization", "Bearer "+a.token)
		req.Header.Set("Upload-Offset", strconv.Itoa(offset))
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer res.Body.Close()
		return res.StatusCode, decodeJSON(res)
	}
	half := len(data) / 2
	if st, out := put(0, data[:half]); st != 200 || int(out["received_bytes"].(float64)) != half {
		t.Fatalf("chunk 1: %d %v", st, out)
	}
	// "App restarted": the client asks where to resume.
	if _, state := a.do("GET", "/v1/uploads/"+sid, nil); int(state["received_bytes"].(float64)) != half {
		t.Fatalf("resume offset wrong: %v", state)
	}
	if st, out := put(0, data[:10]); st != 409 || out["errors"].(map[string]any)["received_bytes"] != strconv.Itoa(half) {
		t.Fatalf("wrong-offset chunk not rejected with the current offset: %d %v", st, out)
	}
	if st, _ := b.do("GET", "/v1/uploads/"+sid, nil); st != 404 {
		t.Fatal("another user can see an upload session")
	}
	if st, _ := a.do("POST", "/v1/uploads/"+sid+"/complete", nil); st != 409 {
		t.Fatal("incomplete upload accepted")
	}
	if st, _ := put(half, data[half:]); st != 200 {
		t.Fatal("chunk 2")
	}
	st, att := a.do("POST", "/v1/uploads/"+sid+"/complete", nil)
	if st != 201 || att["quality"] != "original" || att["has_original"] != true {
		t.Fatalf("complete: %d %v", st, att)
	}
	if _, again := a.do("POST", "/v1/uploads/"+sid+"/complete", nil); again["id"] != att["id"] {
		t.Fatal("repeating complete created a different attachment")
	}
	if att["width"].(float64) != 4096 {
		t.Fatalf("HD delivery copy should be 4096 wide, got %v", att["width"])
	}
	attID := att["id"].(string)
	if st, out := a.sendContent(conv, map[string]any{"v": 1, "type": "image"}, map[string]any{"attachment_id": attID}); st != 201 {
		t.Fatalf("send: %d %v", st, out)
	}

	// --- the recipient gets the HD copy and can download the true original ---
	_, _, hd := b.download(t, "/v1/attachments/"+attID)
	if bytes.Contains(hd, []byte(locationCanary)) {
		t.Fatal("location in HD copy")
	}
	st, hdr, orig := b.download(t, "/v1/attachments/"+attID+"/original")
	if st != 200 || hdr.Get("Content-Type") != "image/jpeg" || hdr.Get("Content-Disposition") == "" {
		t.Fatalf("original download: %d %v", st, hdr)
	}
	if bytes.Contains(orig, []byte(locationCanary)) {
		t.Fatal("location metadata in the original (OD-22: stripped by default)")
	}
	origImg, err := jpeg.Decode(bytes.NewReader(orig))
	if err != nil || !pixelsEqual(origImg, srcImg) {
		t.Fatal("original-quality download is not pixel-identical to what was sent")
	}
	ms := b.messages(t, conv, "after_seq=0")
	if a := ms[len(ms)-1]["attachment"].(map[string]any); a["has_original"] != true || a["quality"] != "original" {
		t.Fatalf("message attachment lacks quality info: %v", a)
	}

	// --- HD mode keeps the source pixels when within limits; no /original ---
	small, smallImg := bigJPEGWithLocation(1200, 800)
	st, hdAtt := a.upload(t, conv, "kind=image&quality=hd", small, nil)
	if st != 201 || hdAtt["has_original"] == true {
		t.Fatalf("hd upload: %d %v", st, hdAtt)
	}
	_, _, hdBytes := a.download(t, "/v1/attachments/"+hdAtt["id"].(string))
	hdImg, _ := jpeg.Decode(bytes.NewReader(hdBytes))
	if !pixelsEqual(hdImg, smallImg) {
		t.Fatal("HD copy of an in-limits photo was recompressed")
	}
	if st, _, _ := a.download(t, "/v1/attachments/"+hdAtt["id"].(string)+"/original"); st != 404 {
		t.Fatal("HD upload exposes an /original")
	}
}

func TestVideoUpload(t *testing.T) {
	ff, err := exec.LookPath("ffmpeg")
	if err != nil {
		t.Skip("ffmpeg not installed")
	}
	dir := t.TempDir()
	in := filepath.Join(dir, "clip.mp4")
	cmd := exec.Command(ff, "-v", "error", "-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30:duration=2", "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
		"-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", "-metadata", "location=+33.9249-018.4241/", "-y", in)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Skipf("cannot make test video: %v %s", err, out)
	}
	data, _ := os.ReadFile(in)
	a, b := newUser(t, "via_"), newUser(t, "vib_")
	conv := befriend(t, a, b)
	st, att := a.upload(t, conv, "kind=video", data, nil)
	if st != 201 || att["mime"] != "video/mp4" || att["codec"] != "avc1" || att["width"].(float64) != 1280 || att["height"].(float64) != 720 {
		t.Fatalf("video upload: %d %v", st, att)
	}
	if d := att["duration_ms"].(float64); d < 1800 || d > 2300 {
		t.Fatalf("duration %v", d)
	}
	if att["has_preview"] != true {
		t.Fatal("no poster frame")
	}
	id := att["id"].(string)
	if st, out := a.sendContent(conv, map[string]any{"v": 1, "type": "video"}, map[string]any{"attachment_id": id}); st != 201 {
		t.Fatalf("send video: %d %v", st, out)
	}
	theApp.Convs.WaitBackground()
	ms := b.messages(t, conv, "after_seq=0")
	if a := ms[len(ms)-1]["attachment"].(map[string]any); a["has_low"] != true {
		t.Fatalf("low rendition missing: %v", a)
	}
	_, _, body := b.download(t, "/v1/attachments/"+id)
	if bytes.Contains(body, []byte("33.9249")) {
		t.Fatal("location metadata survived in the video")
	}
	if len(body) != len(data) {
		t.Fatal("video size changed: metadata must be neutralised in place, not re-encoded")
	}
	// Streaming: range requests work.
	req, _ := http.NewRequest("GET", server.URL+"/v1/attachments/"+id+"/low", nil)
	req.Header.Set("Authorization", "Bearer "+b.token)
	req.Header.Set("Range", "bytes=0-99")
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	res.Body.Close()
	if res.StatusCode != 206 || res.Header.Get("Content-Type") != "video/mp4" {
		t.Fatalf("range request on low rendition: %d %s", res.StatusCode, res.Header.Get("Content-Type"))
	}
	if st, _ := a.do("POST", "/v1/uploads", map[string]any{"conversation_id": conv, "kind": "video", "size_bytes": 600 << 20}); st != 413 {
		t.Fatalf("oversized video session accepted: %d", st)
	}
}

func decodeJSON(res *http.Response) map[string]any {
	var out map[string]any
	_ = json.NewDecoder(res.Body).Decode(&out)
	return out
}

func TestPresence(t *testing.T) {
	a, b, stranger := newUser(t, "pa_"), newUser(t, "pb_"), newUser(t, "px_")
	for _, u := range []user{a, b, stranger} { // online status is off by default for new accounts
		u.do("PATCH", "/v1/me", map[string]any{"show_online": true})
	}
	befriend(t, a, b)
	wsA := dialWS(t, a.token)
	online := func(u user) map[string]bool {
		_, out := u.do("GET", "/v1/presence", nil)
		m := map[string]bool{}
		for _, id := range out["online"].([]any) {
			m[id.(string)] = true
		}
		return m
	}
	wsB := dialWS(t, b.token)
	wsA.waitFor(3*time.Second, func(e map[string]any) bool {
		return e["type"] == "presence" && e["account_id"] == b.id && e["online"] == true
	})
	if !online(a)[b.id] {
		t.Fatal("contact not shown online")
	}
	_ = dialWS(t, stranger.token)
	if online(a)[stranger.id] || online(stranger)[a.id] {
		t.Fatal("presence leaked to/from a non-contact")
	}
	// b hides presence: a no longer sees b.
	if st, me := b.do("PATCH", "/v1/me", map[string]any{"show_online": false}); st != 200 || me["show_online"] != false {
		t.Fatalf("toggle: %d %v", st, me)
	}
	if online(a)[b.id] {
		t.Fatal("hidden presence still visible")
	}
	// Reciprocal: b also no longer sees a.
	if online(b)[a.id] {
		t.Fatal("presence must be reciprocal")
	}
	b.do("PATCH", "/v1/me", map[string]any{"show_online": true})
	wsB.conn.CloseNow()
	wsA.waitFor(3*time.Second, func(e map[string]any) bool {
		return e["type"] == "presence" && e["account_id"] == b.id && e["online"] == false
	})
}
