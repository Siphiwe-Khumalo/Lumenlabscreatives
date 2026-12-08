package app_test

import (
	"crypto/hmac"
	"crypto/sha1"
	"encoding/base32"
	"encoding/binary"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

func TestWeakPasswordRejected(t *testing.T) {
	c := &client{t: t}
	name := uniq("weak_")
	st, out := c.do("POST", "/v1/accounts", map[string]any{"email": name + "@example.test", "username": name, "password": "Password123", "display_name": "x", "platform": "android"})
	if st != 422 || out["code"] != "weak_password" {
		t.Fatalf("common password accepted: %d %v", st, out)
	}
}

func TestFailedLoginBackoffPerAccount(t *testing.T) {
	name := uniq("lock_")
	_, _ = register(t, name)
	anon := &client{t: t}
	for i := 0; i < 10; i++ {
		if st, _ := anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": fmt.Sprintf("wrong password %d", i)}); st != 401 {
			t.Fatalf("attempt %d: %d", i, st)
		}
	}
	// Even the right password is refused while the account is backing off.
	if st, out := anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password"}); st != 429 {
		t.Fatalf("expected 429 during backoff, got %d %v", st, out)
	}
}

func TestDeviceListAndRevoke(t *testing.T) {
	name := uniq("dev_")
	a, _ := register(t, name)
	b := &client{t: t}
	st, out := b.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password", "platform": "ios"})
	if st != 200 {
		t.Fatalf("second login: %d %v", st, out)
	}
	b.token = out["access_token"].(string)
	bDevice := out["device_id"].(string)

	st, out = a.do("GET", "/v1/me/devices", nil)
	devs, _ := out["devices"].([]any)
	if st != 200 || len(devs) != 2 {
		t.Fatalf("devices: %d %v", st, out)
	}
	currentID := ""
	for _, d := range devs {
		if m := d.(map[string]any); m["current"] == true {
			currentID = m["id"].(string)
		}
	}
	if currentID == "" || currentID == bDevice {
		t.Fatalf("current device not marked: %v", devs)
	}
	if st, _ = a.do("DELETE", "/v1/me/devices/"+currentID, nil); st != 400 {
		t.Fatalf("revoking own device: %d", st)
	}
	if st, _ = a.do("DELETE", "/v1/me/devices/"+bDevice, nil); st != 204 {
		t.Fatalf("revoke: %d", st)
	}
	if st, _ = b.do("GET", "/v1/me", nil); st != 401 {
		t.Fatalf("revoked device still signed in: %d", st)
	}
	if st, _ = a.do("DELETE", "/v1/me/devices/"+bDevice, nil); st != 404 {
		t.Fatalf("second revoke: %d", st)
	}
}

func TestRevokeOtherSessions(t *testing.T) {
	name := uniq("oth_")
	a, _ := register(t, name)
	b := &client{t: t}
	_, out := b.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password", "platform": "ios"})
	b.token = out["access_token"].(string)
	if st, _ := a.do("POST", "/v1/me/sessions/revoke-others", nil); st != 204 {
		t.Fatalf("revoke-others: %d", st)
	}
	if st, _ := b.do("GET", "/v1/me", nil); st != 401 {
		t.Fatalf("other session still valid: %d", st)
	}
	if st, _ := a.do("GET", "/v1/me", nil); st != 200 {
		t.Fatalf("current session was revoked: %d", st)
	}
}

// testTOTP is an independent RFC 6238 implementation so the test doesn't just echo the server's.
func testTOTP(t *testing.T, b32 string, at time.Time) string {
	t.Helper()
	key, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(b32)
	if err != nil {
		t.Fatal(err)
	}
	var msg [8]byte
	binary.BigEndian.PutUint64(msg[:], uint64(at.Unix()/30))
	m := hmac.New(sha1.New, key)
	m.Write(msg[:])
	sum := m.Sum(nil)
	o := sum[len(sum)-1] & 0x0f
	n := (uint32(sum[o]&0x7f) << 24) | uint32(sum[o+1])<<16 | uint32(sum[o+2])<<8 | uint32(sum[o+3])
	return fmt.Sprintf("%06d", n%1_000_000)
}

func TestTwoFactorLogin(t *testing.T) {
	name := uniq("tfa_")
	a, _ := register(t, name)
	st, out := a.do("POST", "/v1/me/2fa/setup", nil)
	secret, _ := out["secret"].(string)
	if st != 200 || secret == "" || !strings.HasPrefix(fmt.Sprint(out["otpauth_uri"]), "otpauth://totp/") {
		t.Fatalf("setup: %d %v", st, out)
	}
	// Setup alone changes nothing: sign-in still works without a code.
	anon := &client{t: t}
	if st, _ = anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password"}); st != 200 {
		t.Fatalf("login before enabling should not need a code: %d", st)
	}
	if st, out = a.do("POST", "/v1/me/2fa/enable", map[string]any{"code": "000000"}); st != 401 || out["code"] != "otp_invalid" {
		t.Fatalf("wrong code accepted: %d %v", st, out)
	}
	code := testTOTP(t, secret, time.Now())
	st, out = a.do("POST", "/v1/me/2fa/enable", map[string]any{"code": code})
	rec, _ := out["recovery_codes"].([]any)
	if st != 200 || len(rec) != 8 {
		t.Fatalf("enable: %d %v", st, out)
	}
	// Now the password alone is not enough.
	if st, out = anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password"}); st != 401 || out["code"] != "otp_required" {
		t.Fatalf("expected otp_required: %d %v", st, out)
	}
	if st, out = anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password", "otp": "123456"}); st != 401 || out["code"] != "otp_invalid" {
		t.Fatalf("expected otp_invalid: %d %v", st, out)
	}
	// A wrong password never reveals whether 2FA is on.
	if st, out = anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "wrong password!"}); st != 401 || out["code"] != "invalid_credentials" {
		t.Fatalf("wrong password: %d %v", st, out)
	}
	// The code used to enable can't be replayed to sign in; the next step's code works.
	next := testTOTP(t, secret, time.Now().Add(30*time.Second))
	if code != next {
		if st, out = anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password", "otp": next}); st != 200 {
			t.Fatalf("valid code rejected: %d %v", st, out)
		}
	}
	// A recovery code works once.
	rc := rec[0].(string)
	if st, out = anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password", "otp": rc}); st != 200 {
		t.Fatalf("recovery code rejected: %d %v", st, out)
	}
	if st, out = anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password", "otp": rc}); st != 401 {
		t.Fatalf("recovery code reused: %d %v", st, out)
	}
}

func TestPollAndEventMessages(t *testing.T) {
	aName, bName := uniq("pl_"), uniq("pm_")
	alice, _ := register(t, aName)
	bob, _ := register(t, bName)
	_, conv := alice.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": bName})
	id := conv["id"].(string)
	_ = bob
	send := func(c *client, payload string) (int, map[string]any) {
		return c.do("POST", "/v1/conversations/"+id+"/messages", map[string]any{
			"client_msg_id": uuid.Must(uuid.NewV7()).String(), "envelope": "plain-v0", "payload": []byte(payload),
		})
	}
	if st, out := send(alice, `{"v":1,"type":"poll","q":"Lunch?","options":["Pizza","Burgers"],"multi":false}`); st != 201 && st != 200 {
		t.Fatalf("poll: %d %v", st, out)
	}
	if st, _ := send(alice, `{"v":1,"type":"poll","q":"Only one option","options":["A"]}`); st != 422 {
		t.Fatalf("one-option poll accepted: %d", st)
	}
	if st, _ := send(alice, `{"v":1,"type":"event","title":"Braai","at":"2026-12-20T16:00:00Z"}`); st != 201 && st != 200 {
		t.Fatalf("event: %d", st)
	}
	if st, _ := send(alice, `{"v":1,"type":"event","title":""}`); st != 422 {
		t.Fatalf("nameless event accepted: %d", st)
	}
	if st, _ := send(alice, `{"v":1,"type":"poll_vote","poll":1,"c":[0]}`); st != 201 && st != 200 {
		t.Fatalf("vote: %d", st)
	}
}
