package identity

import (
	"strings"
	"testing"
)

func TestValidateUsername(t *testing.T) {
	valid := []string{"lerato", "lerato.m", "a_b", "abc", "x9_", strings.Repeat("a", 30)}
	for _, u := range valid {
		if err := ValidateUsername(u); err != nil {
			t.Errorf("%q should be valid: %v", u, err)
		}
	}
	invalid := []string{"ab", strings.Repeat("a", 31), ".abc", "abc.", "a..b", "Abc", "ab c", "ab-c", "lérato", "аdmin" /* Cyrillic а */, ""}
	for _, u := range invalid {
		if err := ValidateUsername(u); err == nil {
			t.Errorf("%q should be invalid", u)
		}
	}
	for _, u := range []string{"admin", "support", "pingo", "pingo_official", "chatlyteam"} {
		if err := ValidateUsername(u); err == nil {
			t.Errorf("%q is reserved and must be rejected", u)
		}
	}
	if NormalizeUsername("  Lerato.M ") != "lerato.m" {
		t.Error("normalisation should trim and lowercase")
	}
}

func TestPasswordHashAndVerify(t *testing.T) {
	h := PasswordHasher{Pepper: []byte(strings.Repeat("p", 32)), Memory: 1024, Time: 1, Threads: 1}
	phc, err := h.Hash("correct horse battery")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(phc, "$argon2id$v=19$m=1024,t=1,p=1$") {
		t.Fatalf("unexpected PHC format: %s", phc)
	}
	if strings.Contains(phc, "correct horse") {
		t.Fatal("hash must not contain the password")
	}
	if ok, _ := h.Verify("correct horse battery", phc); !ok {
		t.Error("correct password rejected")
	}
	if ok, _ := h.Verify("wrong password", phc); ok {
		t.Error("wrong password accepted")
	}
	other := h
	other.Pepper = []byte(strings.Repeat("q", 32))
	if ok, _ := other.Verify("correct horse battery", phc); ok {
		t.Error("verification must depend on the pepper")
	}
	phc2, _ := h.Hash("correct horse battery")
	if phc == phc2 {
		t.Error("salts must make hashes unique")
	}
	if _, err := h.Verify("x", "$bcrypt$nope"); err == nil {
		t.Error("unknown hash format must error")
	}
}

func TestValidatePassword(t *testing.T) {
	if ValidatePassword("short") == nil {
		t.Error("short password accepted")
	}
	if ValidatePassword(strings.Repeat("x", 257)) == nil {
		t.Error("overlong password accepted")
	}
	if ValidatePassword("long enough") != nil {
		t.Error("valid password rejected")
	}
}

func TestTokensAreRandomAndHashed(t *testing.T) {
	a, ha := newToken()
	b, _ := newToken()
	if a == b || len(a) < 40 {
		t.Fatal("tokens must be long and unique")
	}
	if string(ha) == a || len(ha) != 32 || string(hashToken(a)) != string(ha) {
		t.Fatal("hash must be SHA-256 of token")
	}
}
