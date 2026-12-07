package app_test

import "testing"

func TestProfileAvatars(t *testing.T) {
	a, b := newUser(t, "av_"), newUser(t, "bv_")
	conv := befriend(t, a, b)
	if st, p := a.do("PATCH", "/v1/me", map[string]any{"avatar": "preset:peeps-3"}); st != 200 || p["avatar"] != "preset:peeps-3" {
		t.Fatalf("preset: %d %v", st, p)
	}
	for _, bad := range []string{"preset:peeps-99", "https://evil.example/x.png", "att:00000000-0000-0000-0000-000000000000"} {
		if st, _ := a.do("PATCH", "/v1/me", map[string]any{"avatar": bad}); st != 422 {
			t.Fatalf("bad avatar %q accepted: %d", bad, st)
		}
	}
	// Other users see it on the profile and in conversation members.
	if _, u := b.do("GET", "/v1/users/"+a.name, nil); u["avatar"] != "preset:peeps-3" {
		t.Fatalf("profile avatar: %v", u)
	}
	_, c := b.do("GET", "/v1/conversations/"+conv, nil)
	if memberIDs(c)[a.id]["avatar"] != "preset:peeps-3" {
		t.Fatal("member avatar missing")
	}
	// Uploaded photo: private until set as the avatar, then visible; metadata stripped by the pipeline.
	st, att := statusUploadPurpose(t, a, "profile", testPNG(400, 400))
	if st != 201 {
		t.Fatalf("upload: %d %v", st, att)
	}
	id := att["id"].(string)
	if st, _, _ := b.download(t, "/v1/attachments/"+id); st != 404 {
		t.Fatal("unused profile photo visible")
	}
	if st, _ := a.do("PATCH", "/v1/me", map[string]any{"avatar": "att:" + id}); st != 200 {
		t.Fatal("set photo")
	}
	if st, _, _ := b.download(t, "/v1/attachments/"+id+"/preview"); st != 200 {
		t.Fatal("profile photo not visible to others")
	}
	// Removing returns to the initials avatar and hides the photo again.
	a.do("PATCH", "/v1/me", map[string]any{"avatar": ""})
	if _, u := b.do("GET", "/v1/users/"+a.name, nil); u["avatar"] != nil {
		t.Fatal("avatar not removed")
	}
	if st, _, _ := b.download(t, "/v1/attachments/"+id); st != 404 {
		t.Fatal("old photo still visible")
	}
}
