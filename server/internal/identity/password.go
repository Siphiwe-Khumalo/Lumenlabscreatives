package identity

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"fmt"
	"strings"
	"unicode/utf8"

	"golang.org/x/crypto/argon2"

	"pingo/server/internal/apperr"
)

// PasswordHasher implements ADR-015: Argon2id over HMAC-SHA256(pepper, password).
// The pepper lives only in the secrets manager / environment, never in the database,
// so a database-only leak does not allow offline guessing.
type PasswordHasher struct {
	Pepper  []byte
	Memory  uint32 // KiB
	Time    uint32
	Threads uint8
}

const (
	minPasswordLen = 8
	maxPasswordLen = 256
	saltLen        = 16
	keyLen         = 32
)

// ValidatePassword enforces length bounds (NIST SP 800-63B style: length over composition rules).
func ValidatePassword(pw string) error {
	n := utf8.RuneCountInString(pw)
	if n < minPasswordLen || len(pw) > maxPasswordLen {
		return &apperr.Error{Status: 422, Code: "invalid_password", Detail: "Passwords must be 8–256 characters."}
	}
	if isCommonPassword(pw) {
		return &apperr.Error{Status: 422, Code: "weak_password", Detail: "That password is too common. Choose something harder to guess."}
	}
	return nil
}

func (h PasswordHasher) prehash(pw string) []byte {
	m := hmac.New(sha256.New, h.Pepper)
	m.Write([]byte(pw))
	return m.Sum(nil)
}

// Hash returns a PHC-format string: $argon2id$v=19$m=..,t=..,p=..$salt$key
func (h PasswordHasher) Hash(pw string) (string, error) {
	salt := make([]byte, saltLen)
	if _, err := rand.Read(salt); err != nil {
		return "", err
	}
	threads := max(h.Threads, 1)
	key := argon2.IDKey(h.prehash(pw), salt, h.Time, h.Memory, threads, keyLen)
	enc := base64.RawStdEncoding
	return fmt.Sprintf("$argon2id$v=%d$m=%d,t=%d,p=%d$%s$%s", argon2.Version, h.Memory, h.Time, threads,
		enc.EncodeToString(salt), enc.EncodeToString(key)), nil
}

// Verify checks pw against a PHC string using the parameters embedded in it.
func (h PasswordHasher) Verify(pw, phc string) (bool, error) {
	parts := strings.Split(phc, "$")
	if len(parts) != 6 || parts[1] != "argon2id" {
		return false, errors.New("password: unsupported hash format")
	}
	var mem, t uint32
	var p uint8
	if _, err := fmt.Sscanf(parts[3], "m=%d,t=%d,p=%d", &mem, &t, &p); err != nil {
		return false, fmt.Errorf("password: bad params: %w", err)
	}
	enc := base64.RawStdEncoding
	salt, err1 := enc.DecodeString(parts[4])
	want, err2 := enc.DecodeString(parts[5])
	if err1 != nil || err2 != nil {
		return false, errors.New("password: bad encoding")
	}
	got := argon2.IDKey(h.prehash(pw), salt, t, mem, p, uint32(len(want)))
	return subtle.ConstantTimeCompare(got, want) == 1, nil
}
