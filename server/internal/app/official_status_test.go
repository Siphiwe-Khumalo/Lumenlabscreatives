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

const officialID = "01900000-0000-7000-8000-0000000000a1"

func adminUpload(t *testing.T, token, kind string, data []byte) (int, map[string]any) {
	t.Helper()
	req, _ := http.NewRequest("POST", server.URL+"/v1/admin/status/media?kind="+kind, bytes.NewReader(data))
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	return res.StatusCode, decodeJSON(res)
}

func officialGroup(t *testing.T, u user) map[string]any {
	t.Helper()
	_, groups := feedIDs(t, u)
	for _, g := range groups {
		if g["author"].(map[string]any)["id"] == officialID {
			return g
		}
	}
	return nil
}

// FR-STO (official statuses): the operator posts photo/video statuses as "Pingo" that every
// user sees; they take reactions but not comments; only the admin token can post or delete.
func TestOfficialStatus(t *testing.T) {
	a, b := newUser(t, "osa_"), newUser(t, "osb_") // not contacts of anyone

	// Wrong or missing admin token: 404, nothing stored.
	if st, _ := adminUpload(t, "wrong-token-wrong-token-wrong-token-xx", "image", testPNG(50, 50)); st != 404 {
		t.Fatalf("upload with wrong token: %d", st)
	}
	if st, _ := adminDo(t, "", "POST", "/v1/admin/status", map[string]any{"client_id": uuid.NewString(), "kind": "text", "body": "x"}); st != 404 {
		t.Fatalf("post without token: %d", st)
	}
	// Users can't post as Pingo through their own endpoints.
	if st, _ := a.do("POST", "/v1/admin/status", map[string]any{"client_id": uuid.NewString(), "kind": "text", "body": "x"}); st != 404 {
		t.Fatalf("user posted an official status: %d", st)
	}

	st, att := adminUpload(t, testAdminToken, "image", testPNG(400, 300))
	if st != 201 {
		t.Fatalf("admin photo upload: %d %v", st, att)
	}
	st, s := adminDo(t, testAdminToken, "POST", "/v1/admin/status", map[string]any{
		"client_id": uuid.NewString(), "kind": "image", "attachment_id": att["id"], "body": "We're live! 🇿🇦"})
	if st != 201 || s["audience"] != "public" {
		t.Fatalf("official post: %d %v", st, s)
	}
	id := s["id"].(string)

	// Everyone sees it, from the Pingo account, and can load the photo.
	for who, u := range map[string]user{"a": a, "b": b} {
		g := officialGroup(t, u)
		if g == nil {
			t.Fatalf("%s does not see the official status", who)
		}
		if name := g["author"].(map[string]any)["display_name"]; name != "Pingo" {
			t.Fatalf("official author name: %v", name)
		}
		if st, _, _ := u.download(t, "/v1/attachments/"+att["id"].(string)); st != 200 {
			t.Fatalf("%s cannot load the official photo: %d", who, st)
		}
	}

	// Reactions yes, comments no.
	if st, _ := a.do("POST", "/v1/status/"+id+"/view", map[string]any{"reaction": "🔥"}); st != 204 {
		t.Fatalf("react to official status: %d", st)
	}
	if st, _ := b.do("POST", "/v1/status/"+id+"/comments", map[string]any{"body": "hi"}); st != 422 {
		t.Fatalf("comment on official status: %d", st)
	}
	if st, list := adminDo(t, testAdminToken, "GET", "/v1/admin/status", nil); st != 200 {
		t.Fatalf("admin list: %d", st)
	} else {
		found := false
		for _, x := range list["statuses"].([]any) {
			m := x.(map[string]any)
			if m["id"] == id {
				found = true
				if m["view_count"].(float64) != 1 {
					t.Fatalf("view count: %v", m["view_count"])
				}
			}
		}
		if !found {
			t.Fatal("admin list misses the status")
		}
	}
	// Users can't delete it; the admin can.
	if st, _ := a.do("DELETE", "/v1/status/"+id, nil); st != 404 {
		t.Fatalf("user deleted the official status: %d", st)
	}
	if st, _ := adminDo(t, testAdminToken, "DELETE", "/v1/admin/status/"+id, nil); st != 204 {
		t.Fatalf("admin delete: %d", st)
	}
	if ids, _ := feedIDs(t, a); ids[id] {
		t.Fatal("deleted official status still in feed")
	}

	// Video statuses (needs ffmpeg to make a clip).
	ff, err := exec.LookPath("ffmpeg")
	if err != nil {
		t.Skip("ffmpeg not installed: video part skipped")
	}
	clip := filepath.Join(t.TempDir(), "clip.mp4")
	if out, err := exec.Command(ff, "-v", "error", "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=2", "-f", "lavfi", "-i", "sine=duration=2",
		"-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", "-y", clip).CombinedOutput(); err != nil {
		t.Skipf("cannot make test video: %v %s", err, out)
	}
	data, _ := os.ReadFile(clip)
	st, vatt := adminUpload(t, testAdminToken, "video", data)
	if st != 201 || vatt["kind"] != "video" {
		t.Fatalf("admin video upload: %d %v", st, vatt)
	}
	st, vs := adminDo(t, testAdminToken, "POST", "/v1/admin/status", map[string]any{"client_id": uuid.NewString(), "kind": "video", "attachment_id": vatt["id"]})
	if st != 201 {
		t.Fatalf("official video post: %d %v", st, vs)
	}
	if g := officialGroup(t, b); g == nil || len(g["statuses"].([]any)) != 1 {
		t.Fatalf("video status not in feed: %v", g)
	}
	adminDo(t, testAdminToken, "DELETE", "/v1/admin/status/"+vs["id"].(string), nil)
}
