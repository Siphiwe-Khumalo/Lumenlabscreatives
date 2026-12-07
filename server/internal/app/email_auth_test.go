package app_test

import (
	"context"
	"testing"

	"pingo/server/internal/mail"
)

func TestEmailRegistrationAndRecovery(t *testing.T) {
	anon := &client{t: t}
	name := uniq("em_")
	email := "Mixed.Case+" + name + "@Example.test"
	norm := "mixed.case+" + name + "@example.test"
	st, out := anon.do("POST", "/v1/accounts", map[string]any{"email": email, "username": name, "password": "a good password", "display_name": "Em"})
	if st != 201 || out["email"] != "m•••@example.test" {
		t.Fatalf("register: %d %v", st, out)
	}
	// Pending accounts cannot sign in (after a correct password only, to avoid enumeration).
	if st, out := anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password"}); st != 403 || out["code"] != "email_unverified" {
		t.Fatalf("pending login: %d %v", st, out)
	}
	if st, _ := anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "wrong password!"}); st != 401 {
		t.Fatal("pending + wrong password must look like any bad login")
	}
	// Same email twice is refused; invalid emails rejected.
	if st, out := anon.do("POST", "/v1/accounts", map[string]any{"email": norm, "username": uniq("em2_"), "password": "a good password", "display_name": "x"}); st != 409 || out["code"] != "email_taken" {
		t.Fatalf("duplicate email: %d %v", st, out)
	}
	if st, _ := anon.do("POST", "/v1/accounts", map[string]any{"email": "not-an-email", "username": uniq("em3_"), "password": "a good password", "display_name": "x"}); st != 422 {
		t.Fatal("invalid email accepted")
	}
	// Resend cooldown.
	if st, out := anon.do("POST", "/v1/email/resend", map[string]any{"email": norm}); st != 429 || out["code"] != "resend_cooldown" {
		t.Fatalf("resend cooldown: %d %v", st, out)
	}
	// Unknown email: resend/forgot reveal nothing.
	for _, path := range []string{"/v1/email/resend", "/v1/password/forgot"} {
		if st, _ := anon.do("POST", path, map[string]any{"email": "nobody-" + name + "@example.test"}); st != 202 {
			t.Fatalf("%s for unknown email: %d", path, st)
		}
	}
	// Wrong codes: 5 attempts, then locked even with the right code.
	code := mailCode(t, norm)
	wrong := "000000"
	if code == wrong {
		wrong = "111111"
	}
	for i := 0; i < 5; i++ {
		if st, _ := anon.do("POST", "/v1/email/verify", map[string]any{"email": norm, "code": wrong}); st != 422 {
			t.Fatalf("wrong code %d: %d", i, st)
		}
	}
	if st, out := anon.do("POST", "/v1/email/verify", map[string]any{"email": norm, "code": code}); st != 429 {
		t.Fatalf("code should be locked after 5 wrong attempts: %d %v", st, out)
	}
	// A fresh code (after the cooldown) works; codes are single use.
	if _, err := testPool.Exec(context.Background(), `UPDATE email_codes SET created_at = now() - interval '2 minutes' WHERE email = $1`, norm); err != nil {
		t.Fatal(err)
	}
	if st, _ := anon.do("POST", "/v1/email/resend", map[string]any{"email": norm}); st != 202 {
		t.Fatal("resend")
	}
	code = mailCode(t, norm)
	st, tok := anon.do("POST", "/v1/email/verify", map[string]any{"email": norm, "code": code, "platform": "web"})
	if st != 200 || tok["access_token"] == nil {
		t.Fatalf("verify: %d %v", st, tok)
	}
	if st, _ := anon.do("POST", "/v1/email/verify", map[string]any{"email": norm, "code": code}); st != 422 {
		t.Fatal("code reused")
	}
	me := &client{t: t, token: tok["access_token"].(string)}
	if _, p := me.do("GET", "/v1/me", nil); p["email"] != norm || p["email_verified"] != true || p["verification"] != "verified" {
		t.Fatalf("me: %v", p)
	}
	// Login with email (any case) works.
	if st, _ := anon.do("POST", "/v1/sessions", map[string]any{"username": email, "password": "a good password"}); st != 200 {
		t.Fatalf("email login: %d", st)
	}

	// Forgot → reset: all sessions revoked, new password works, old fails.
	if st, _ := anon.do("POST", "/v1/password/forgot", map[string]any{"email": norm}); st != 202 {
		t.Fatal("forgot")
	}
	rc := mailCode(t, norm)
	if st, _ := anon.do("POST", "/v1/password/reset", map[string]any{"email": norm, "code": rc, "new_password": "short"}); st != 422 {
		t.Fatal("weak password accepted")
	}
	if st, out := anon.do("POST", "/v1/password/reset", map[string]any{"email": norm, "code": rc, "new_password": "a brand new passphrase"}); st != 204 {
		t.Fatalf("reset: %d %v", st, out)
	}
	if st, _ := me.do("GET", "/v1/me", nil); st != 401 {
		t.Fatal("old session survived a password reset")
	}
	if st, _ := anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a good password"}); st != 401 {
		t.Fatal("old password still works")
	}
	_, t2 := anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a brand new passphrase"})
	me = &client{t: t, token: t2["access_token"].(string)}

	// Change password: needs the current one; other sessions signed out, this one kept.
	_, t3 := anon.do("POST", "/v1/sessions", map[string]any{"username": name, "password": "a brand new passphrase"})
	other := &client{t: t, token: t3["access_token"].(string)}
	if st, _ := me.do("POST", "/v1/me/password", map[string]any{"current_password": "nope nope nope", "new_password": "another passphrase"}); st != 403 {
		t.Fatal("password changed without the current password")
	}
	if st, _ := me.do("POST", "/v1/me/password", map[string]any{"current_password": "a brand new passphrase", "new_password": "another passphrase"}); st != 204 {
		t.Fatal("change password")
	}
	if st, _ := other.do("GET", "/v1/me", nil); st != 401 {
		t.Fatal("other device not signed out")
	}
	if st, _ := me.do("GET", "/v1/me", nil); st != 200 {
		t.Fatal("current device signed out")
	}

	// Email change: code to the new address; old address notified.
	newEmail := "new-" + name + "@example.test"
	if st, _ := me.do("POST", "/v1/me/email", map[string]any{"email": newEmail, "password": "another passphrase"}); st != 202 {
		t.Fatal("request email change")
	}
	if st, _ := me.do("POST", "/v1/me/email/confirm", map[string]any{"email": newEmail, "code": mailCode(t, newEmail)}); st != 204 {
		t.Fatal("confirm email change")
	}
	if m, _ := theApp.Mail.(*mail.Memory).Latest(norm); m.Subject != "Your Pingo email was changed" {
		t.Fatalf("old address not notified: %q", m.Subject)
	}
	if _, p := me.do("GET", "/v1/me", nil); p["email"] != newEmail {
		t.Fatal("email not changed")
	}
}

func TestLegacyAccountsKeepWorkingAndCanAddEmail(t *testing.T) {
	// Accounts created before email verification existed are 'legacy': they still sign in.
	u := newUser(t, "lg_")
	if _, err := testPool.Exec(context.Background(), `UPDATE accounts SET verification = 'legacy' WHERE id = $1; `, u.id); err != nil {
		t.Fatal(err)
	}
	if _, err := testPool.Exec(context.Background(), `DELETE FROM account_emails WHERE account_id = $1`, u.id); err != nil {
		t.Fatal(err)
	}
	anon := &client{t: t}
	if st, _ := anon.do("POST", "/v1/sessions", map[string]any{"username": u.name, "password": "a good password"}); st != 200 {
		t.Fatalf("legacy login: %d", st)
	}
	if _, p := u.do("GET", "/v1/me", nil); p["verification"] != "legacy" || p["email"] != nil && p["email"] != "" {
		t.Fatalf("legacy me: %v", p)
	}
	e := "added-" + u.name + "@example.test"
	u.do("POST", "/v1/me/email", map[string]any{"email": e, "password": "a good password"})
	if st, _ := u.do("POST", "/v1/me/email/confirm", map[string]any{"email": e, "code": mailCode(t, e)}); st != 204 {
		t.Fatal("legacy add email")
	}
	if _, p := u.do("GET", "/v1/me", nil); p["verification"] != "verified" {
		t.Fatalf("not verified: %v", p)
	}
	// Optional phone: international format, owner-only.
	if st, _ := u.do("PATCH", "/v1/me", map[string]any{"phone": "082 123 4567"}); st != 422 {
		t.Fatal("non-international phone accepted")
	}
	if st, p := u.do("PATCH", "/v1/me", map[string]any{"phone": "+27 82 123 4567"}); st != 200 || p["phone"] != "+27821234567" {
		t.Fatalf("phone: %d %v", st, p)
	}
	other := newUser(t, "lo_")
	if _, pub := other.do("GET", "/v1/users/"+u.name, nil); pub["phone"] != nil || pub["email"] != nil {
		t.Fatalf("private details leaked to another user: %v", pub)
	}
}
