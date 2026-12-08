package app_test

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const testAdminToken = "test-admin-token-0123456789abcdef0123456789"

func adminDo(t *testing.T, token, method, path string, body any) (int, map[string]any) {
	t.Helper()
	var r *bytes.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		r = bytes.NewReader(b)
	} else {
		r = bytes.NewReader(nil)
	}
	req, _ := http.NewRequest(method, server.URL+path, r)
	req.Header.Set("Content-Type", "application/json")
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

func TestUpdatesAndFeatureFlags(t *testing.T) {
	sha := strings.Repeat("ab", 32)
	// Admin endpoints are hidden without the token.
	if st, _ := adminDo(t, "", "POST", "/v1/admin/releases", map[string]any{}); st != 404 {
		t.Fatalf("admin without token: %d", st)
	}
	if st, _ := adminDo(t, "wrong-token-wrong-token-wrong-token-xx", "GET", "/v1/admin/flags", nil); st != 404 {
		t.Fatal("admin with wrong token")
	}
	// Validation: Android needs HTTPS + SHA-256.
	if st, _ := adminDo(t, testAdminToken, "POST", "/v1/admin/releases", map[string]any{"platform": "android", "version": "1.1.0", "build": 2, "url": "http://x/a.apk", "sha256": sha}); st != 422 {
		t.Fatal("http APK accepted")
	}
	if st, _ := adminDo(t, testAdminToken, "POST", "/v1/admin/releases", map[string]any{"platform": "android", "version": "1.1.0", "build": 2, "url": "https://dl.example/a.apk"}); st != 422 {
		t.Fatal("APK without sha256 accepted")
	}
	mk := func(platform, ver string, build, min int, mandatory, published bool, url string) map[string]any {
		st, r := adminDo(t, testAdminToken, "POST", "/v1/admin/releases", map[string]any{"platform": platform, "version": ver, "build": build, "min_supported": min,
			"mandatory": mandatory, "notes": "Notes " + ver, "url": url, "sha256": sha, "published": published})
		if st != 201 {
			t.Fatalf("create release %s: %d %v", ver, st, r)
		}
		return r
	}
	mk("android", "1.1.0", 2, 1, false, true, "https://dl.example/pingo-2.apk")
	draft := mk("android", "1.2.0", 3, 2, false, false, "https://dl.example/pingo-3.apk")
	mk("ios", "1.1.0", 2, 1, false, true, "https://testflight.apple.com/join/ABC")
	if st, _ := adminDo(t, testAdminToken, "POST", "/v1/admin/releases", map[string]any{"platform": "android", "version": "9.9.9", "build": 2, "url": "https://x/a.apk", "sha256": sha}); st != 409 {
		t.Fatal("duplicate build accepted")
	}

	check := func(platform string, build int) map[string]any {
		_, r := adminDo(t, "", "GET", "/v1/app/update?platform="+platform+"&build="+itoa(build), nil)
		return r
	}
	if r := check("android", 1); r["update_available"] != true || r["mandatory"] != false || r["latest"].(map[string]any)["build"].(float64) != 2 {
		t.Fatalf("optional update: %v", r)
	}
	if r := check("android", 2); r["update_available"] != false {
		t.Fatalf("up to date: %v", r)
	}
	// Publishing the draft (min_supported 2) makes build 1 a mandatory update; history has notes.
	if st, _ := adminDo(t, testAdminToken, "PATCH", "/v1/admin/releases/"+draft["id"].(string), map[string]any{"published": true}); st != 204 {
		t.Fatal("publish")
	}
	if r := check("android", 1); r["mandatory"] != true || len(r["history"].([]any)) != 2 || r["latest"].(map[string]any)["sha256"] != sha {
		t.Fatalf("mandatory: %v", r)
	}
	if r := check("android", 2); r["mandatory"] != false || r["update_available"] != true {
		t.Fatalf("optional for build 2: %v", r)
	}
	if r := check("ios", 1); r["latest"].(map[string]any)["url"] != "https://testflight.apple.com/join/ABC" {
		t.Fatalf("ios: %v", r)
	}
	if r := check("web", 1); r["update_available"] != false {
		t.Fatal("web update")
	}

	// Flags: defaults, kill switch enforced server-side, platform scoping, rollout.
	a, b := newUser(t, "ff_"), newUser(t, "fg_")
	conv := befriend(t, a, b)
	_, cfg := a.do("GET", "/v1/app/config?platform=android&build=1", nil)
	fl := cfg["flags"].(map[string]any)
	if fl["calls"] != true || fl["pingo_ai"] != true || fl["experimental"] != false || fl["studio"] != true {
		t.Fatalf("defaults: %v", fl)
	}
	adminDo(t, testAdminToken, "PUT", "/v1/admin/flags/calls", map[string]any{"enabled": false})
	if st, _ := a.do("POST", "/v1/calls", map[string]any{"conversation_id": conv}); st != 503 {
		t.Fatalf("disabled calls still work: %d", st)
	}
	_, cfg = a.do("GET", "/v1/app/config?platform=android&build=1", nil)
	if cfg["flags"].(map[string]any)["calls"] != false {
		t.Fatal("flag not off")
	}
	adminDo(t, testAdminToken, "PUT", "/v1/admin/flags/calls", map[string]any{"enabled": true, "platforms": []string{"android"}})
	if _, c := a.do("GET", "/v1/app/config?platform=ios&build=1", nil); c["flags"].(map[string]any)["calls"] != false {
		t.Fatal("platform scoping")
	}
	if st, o := a.do("POST", "/v1/calls", map[string]any{"conversation_id": conv}); st != 201 {
		t.Fatalf("re-enabled calls: %d %v", st, o)
	} else {
		a.do("POST", "/v1/calls/"+o["call"].(map[string]any)["id"].(string)+"/end", nil)
	}
	adminDo(t, testAdminToken, "PUT", "/v1/admin/flags/calls", map[string]any{"platforms": []string{"android", "ios", "web"}})
	adminDo(t, testAdminToken, "PUT", "/v1/admin/flags/experimental", map[string]any{"enabled": true, "rollout_percent": 0})
	if _, c := a.do("GET", "/v1/app/config?platform=web&build=1", nil); c["flags"].(map[string]any)["experimental"] != false {
		t.Fatal("0% rollout enabled")
	}
	adminDo(t, testAdminToken, "PUT", "/v1/admin/flags/experimental", map[string]any{"rollout_percent": 100, "min_build": 5})
	if _, c := a.do("GET", "/v1/app/config?platform=web&build=4", nil); c["flags"].(map[string]any)["experimental"] != false {
		t.Fatal("min_build ignored")
	}
	if _, c := a.do("GET", "/v1/app/config?platform=web&build=5", nil); c["flags"].(map[string]any)["experimental"] != true {
		t.Fatal("100% rollout off")
	}
	adminDo(t, testAdminToken, "PUT", "/v1/admin/flags/experimental", map[string]any{"enabled": false, "min_build": 0})
	if st, _ := adminDo(t, testAdminToken, "PUT", "/v1/admin/flags/Bad-Key", map[string]any{"enabled": true}); st != 422 {
		t.Fatal("bad key accepted")
	}
	// Config needs a session.
	if st, _ := adminDo(t, "", "GET", "/v1/app/config", nil); st != 401 {
		t.Fatal("config without auth")
	}
}

func itoa(n int) string { b, _ := json.Marshal(n); return string(b) }

func TestAutoPublishAPKs(t *testing.T) {
	dir := t.TempDir()
	os.WriteFile(filepath.Join(dir, "pingo-9.9.9+999.apk"), []byte("fake apk bytes"), 0o600)
	os.WriteFile(filepath.Join(dir, "pingo-9.9.9+999.txt"), []byte("Fixed light mode\n"), 0o600)
	os.WriteFile(filepath.Join(dir, "notes.txt"), []byte("ignored"), 0o600)
	n, err := theApp.Config.AutoPublishAPKs(t.Context(), dir, "https://pingo.example")
	if err != nil || n != 1 {
		t.Fatalf("auto publish: %d %v", n, err)
	}
	if n, _ := theApp.Config.AutoPublishAPKs(t.Context(), dir, "https://pingo.example"); n != 0 {
		t.Fatal("republished an existing build")
	}
	defer func() { // hide it from other tests
		_, rs := adminDo(t, testAdminToken, "GET", "/v1/admin/releases", nil)
		for _, r := range rs["releases"].([]any) {
			if m := r.(map[string]any); m["build"].(float64) == 999 {
				adminDo(t, testAdminToken, "PATCH", "/v1/admin/releases/"+m["id"].(string), map[string]any{"published": false})
			}
		}
	}()
	_, r := adminDo(t, "", "GET", "/v1/app/update?platform=android&build=3", nil)
	l := r["latest"].(map[string]any)
	sum := sha256.Sum256([]byte("fake apk bytes"))
	if r["update_available"] != true || l["version"] != "9.9.9" || l["url"] != "https://pingo.example/download/pingo-9.9.9+999.apk" ||
		l["sha256"] != hex.EncodeToString(sum[:]) || l["notes"] != "Fixed light mode" {
		t.Fatalf("update info: %v", r)
	}
	if n, _ := theApp.Config.AutoPublishAPKs(t.Context(), dir, "http://insecure.example"); n != 0 {
		t.Fatal("published with a non-HTTPS base URL")
	}
}
