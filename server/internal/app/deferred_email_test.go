package app_test

import (
	"testing"

	"pingo/server/internal/mail"
)

// Temporary launch mode: accounts activate without an email code, but the email is never
// treated as verified (no password reset to it, clearly flagged).
func TestDeferredEmailVerification(t *testing.T) {
	theApp.Identity.SetDeferredEmailVerification(true)
	defer theApp.Identity.SetDeferredEmailVerification(false)
	mem := theApp.Mail.(*mail.Memory)

	c := &client{t: t}
	email := "launch_user@example.test"
	st, out := c.do("POST", "/v1/accounts", map[string]any{"email": email, "username": "launch_user", "password": "a good password", "display_name": "Launch", "platform": "android"})
	if st != 201 || out["status"] != "activated" || out["email_verified"] != false || out["tokens"] == nil {
		t.Fatalf("register: %d %v", st, out)
	}
	if mem.Count(email) != 0 {
		t.Fatal("an email was sent in deferred mode")
	}
	c.token = out["tokens"].(map[string]any)["access_token"].(string)
	_, me := c.do("GET", "/v1/me", nil)
	if me["verification"] != "activated" || me["email_verified"] != false || me["email"] != email {
		t.Fatalf("me: %v", me)
	}
	// Password login works (username or email).
	if st, l := c.do("POST", "/v1/sessions", map[string]any{"username": email, "password": "a good password", "platform": "web"}); st != 200 || l["access_token"] == nil {
		t.Fatalf("login: %d %v", st, l)
	}
	if st, _ := c.do("POST", "/v1/sessions", map[string]any{"username": "launch_user", "password": "wrong password!!", "platform": "web"}); st != 401 {
		t.Fatalf("wrong password: %d", st)
	}
	// The same email can't be claimed twice; nobody gets in without the password.
	other := &client{t: t}
	if st, _ := other.do("POST", "/v1/accounts", map[string]any{"email": email, "username": "someone_else", "password": "a good password", "display_name": "X"}); st != 409 {
		t.Fatalf("duplicate email: %d", st)
	}
	// No password reset to an unverified address (the mailbox owner may not be the account owner).
	if st, _ := other.do("POST", "/v1/password/forgot", map[string]any{"email": email}); st >= 300 {
		t.Fatalf("forgot: %d", st)
	}
	if mem.Count(email) != 0 {
		t.Fatal("reset code sent to an unverified email")
	}
	// Signed-in password change still works.
	if st, _ := c.do("POST", "/v1/me/password", map[string]any{"current_password": "a good password", "new_password": "another good password"}); st >= 300 {
		t.Fatalf("change password: %d", st)
	}
	// Switching back to required verification: existing activated accounts keep working.
	theApp.Identity.SetDeferredEmailVerification(false)
	if st, _ := c.do("POST", "/v1/sessions", map[string]any{"username": "launch_user", "password": "another good password", "platform": "web"}); st != 200 {
		t.Fatalf("login after switching mode: %d", st)
	}
	if _, o := (&client{t: t}).do("POST", "/v1/accounts", map[string]any{"email": "next@example.test", "username": "next_user", "password": "a good password", "display_name": "N"}); o["status"] != "pending_verification" {
		t.Fatalf("required mode: %v", o)
	}
}
