package identity

import (
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha1" //nolint:gosec // RFC 6238 default; authenticator apps expect HMAC-SHA1
	"crypto/sha256"
	"encoding/base32"
	"encoding/binary"
	"errors"
	"fmt"
	"net/url"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
)

// Authenticator-app two-factor sign-in (RFC 6238: HMAC-SHA1, 6 digits, 30 s steps, ±1 step
// of clock drift). Standard library only.

var errOTPRequired = &apperr.Error{Status: 401, Code: "otp_required", Detail: "Enter the 6-digit code from your authenticator app."}
var errOTPInvalid = &apperr.Error{Status: 401, Code: "otp_invalid", Detail: "That code didn't work. Check the code and try again."}

func hotp(secret []byte, step int64) string {
	var b [8]byte
	binary.BigEndian.PutUint64(b[:], uint64(step))
	m := hmac.New(sha1.New, secret)
	m.Write(b[:])
	sum := m.Sum(nil)
	off := sum[len(sum)-1] & 0x0f
	n := (uint32(sum[off]&0x7f) << 24) | uint32(sum[off+1])<<16 | uint32(sum[off+2])<<8 | uint32(sum[off+3])
	return fmt.Sprintf("%06d", n%1_000_000)
}

// matchTOTP returns the matching step within ±1 of now, or 0.
func matchTOTP(secret []byte, code string, now time.Time) int64 {
	code = strings.ReplaceAll(strings.TrimSpace(code), " ", "")
	if len(code) != 6 {
		return 0
	}
	cur := now.Unix() / 30
	for d := int64(-1); d <= 1; d++ {
		if hmac.Equal([]byte(hotp(secret, cur+d)), []byte(code)) {
			return cur + d
		}
	}
	return 0
}

func (s *Service) totpKey() []byte {
	m := hmac.New(sha256.New, s.hasher.Pepper)
	m.Write([]byte("pingo-totp-secret-v1"))
	return m.Sum(nil)
}

func (s *Service) sealSecret(secret []byte) ([]byte, error) {
	blk, err := aes.NewCipher(s.totpKey())
	if err != nil {
		return nil, err
	}
	g, err := cipher.NewGCM(blk)
	if err != nil {
		return nil, err
	}
	nonce := make([]byte, g.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return nil, err
	}
	return g.Seal(nonce, nonce, secret, nil), nil
}

func (s *Service) openSecret(sealed []byte) ([]byte, error) {
	blk, err := aes.NewCipher(s.totpKey())
	if err != nil {
		return nil, err
	}
	g, err := cipher.NewGCM(blk)
	if err != nil {
		return nil, err
	}
	if len(sealed) < g.NonceSize() {
		return nil, errors.New("bad totp secret")
	}
	return g.Open(nil, sealed[:g.NonceSize()], sealed[g.NonceSize():], nil)
}

// TwoFactorSetup is what the app shows while enrolling: the secret (to type) and a QR payload.
type TwoFactorSetup struct {
	Secret string `json:"secret"`
	URI    string `json:"otpauth_uri"`
}

// BeginTwoFactor creates (or restarts) a pending enrolment. It does nothing to sign-in until
// confirmed with a valid code.
func (s *Service) BeginTwoFactor(ctx context.Context, p auth.Principal) (TwoFactorSetup, error) {
	var enabled bool
	err := s.pool.QueryRow(ctx, `SELECT enabled_at IS NOT NULL FROM totp_credentials WHERE account_id = $1`, p.AccountID).Scan(&enabled)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return TwoFactorSetup{}, err
	}
	if enabled {
		return TwoFactorSetup{}, &apperr.Error{Status: 409, Code: "two_factor_enabled", Detail: "Two-factor sign-in is already on."}
	}
	var username string
	if err := s.pool.QueryRow(ctx, `SELECT display_form FROM usernames WHERE account_id = $1 AND state = 'active' LIMIT 1`, p.AccountID).Scan(&username); err != nil {
		return TwoFactorSetup{}, err
	}
	secret := make([]byte, 20)
	if _, err := rand.Read(secret); err != nil {
		return TwoFactorSetup{}, err
	}
	sealed, err := s.sealSecret(secret)
	if err != nil {
		return TwoFactorSetup{}, err
	}
	if _, err := s.pool.Exec(ctx, `INSERT INTO totp_credentials (account_id, secret_enc) VALUES ($1, $2)
		ON CONFLICT (account_id) DO UPDATE SET secret_enc = $2, enabled_at = NULL, last_step = 0, created_at = now()`, p.AccountID, sealed); err != nil {
		return TwoFactorSetup{}, err
	}
	b32 := base32.StdEncoding.WithPadding(base32.NoPadding).EncodeToString(secret)
	label := url.PathEscape("Pingo:" + username)
	return TwoFactorSetup{Secret: b32, URI: fmt.Sprintf("otpauth://totp/%s?secret=%s&issuer=Pingo&algorithm=SHA1&digits=6&period=30", label, b32)}, nil
}

func newRecoveryCode() string {
	b := make([]byte, 5)
	_, _ = rand.Read(b)
	s := strings.ToLower(base32.StdEncoding.WithPadding(base32.NoPadding).EncodeToString(b)) // 8 chars
	return s[:4] + "-" + s[4:]
}

func hashRecovery(code string) []byte {
	h := sha256.Sum256([]byte(strings.ReplaceAll(strings.ToLower(strings.TrimSpace(code)), "-", "")))
	return h[:]
}

// ConfirmTwoFactor turns two-factor on after the user proves their app works, and returns
// one-time recovery codes (shown once; only hashes are stored).
func (s *Service) ConfirmTwoFactor(ctx context.Context, p auth.Principal, code string) ([]string, error) {
	var codes []string
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		var sealed []byte
		var enabled bool
		if err := tx.QueryRow(ctx, `SELECT secret_enc, enabled_at IS NOT NULL FROM totp_credentials WHERE account_id = $1 FOR UPDATE`, p.AccountID).Scan(&sealed, &enabled); err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				return apperr.BadRequest("Start two-factor setup first.")
			}
			return err
		}
		if enabled {
			return &apperr.Error{Status: 409, Code: "two_factor_enabled", Detail: "Two-factor sign-in is already on."}
		}
		secret, err := s.openSecret(sealed)
		if err != nil {
			return err
		}
		step := matchTOTP(secret, code, s.now())
		if step == 0 {
			return errOTPInvalid
		}
		if _, err := tx.Exec(ctx, `UPDATE totp_credentials SET enabled_at = now(), last_step = $2 WHERE account_id = $1`, p.AccountID, step); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `DELETE FROM totp_recovery_codes WHERE account_id = $1`, p.AccountID); err != nil {
			return err
		}
		for i := 0; i < 8; i++ {
			c := newRecoveryCode()
			codes = append(codes, c)
			if _, err := tx.Exec(ctx, `INSERT INTO totp_recovery_codes (account_id, code_hash) VALUES ($1, $2) ON CONFLICT DO NOTHING`, p.AccountID, hashRecovery(c)); err != nil {
				return err
			}
		}
		s.event(ctx, tx, p.AccountID, "two_factor_enabled", "")
		return nil
	})
	return codes, err
}

// TwoFactorEnabled reports whether the account requires a code at sign-in.
func (s *Service) TwoFactorEnabled(ctx context.Context, accountID uuid.UUID) (bool, error) {
	var on bool
	err := s.pool.QueryRow(ctx, `SELECT enabled_at IS NOT NULL FROM totp_credentials WHERE account_id = $1`, accountID).Scan(&on)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return on, err
}

// checkSecondFactor validates an authenticator code (once per step) or a recovery code.
func (s *Service) checkSecondFactor(ctx context.Context, accountID uuid.UUID, code string) (bool, error) {
	ok := false
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		var sealed []byte
		var last int64
		if err := tx.QueryRow(ctx, `SELECT secret_enc, last_step FROM totp_credentials WHERE account_id = $1 AND enabled_at IS NOT NULL FOR UPDATE`, accountID).Scan(&sealed, &last); err != nil {
			return err
		}
		secret, err := s.openSecret(sealed)
		if err != nil {
			return err
		}
		if step := matchTOTP(secret, code, s.now()); step != 0 {
			if step <= last {
				return nil // replay of an already-used code
			}
			_, err := tx.Exec(ctx, `UPDATE totp_credentials SET last_step = $2 WHERE account_id = $1`, accountID, step)
			ok = err == nil
			return err
		}
		tag, err := tx.Exec(ctx, `UPDATE totp_recovery_codes SET used_at = now() WHERE account_id = $1 AND code_hash = $2 AND used_at IS NULL`, accountID, hashRecovery(code))
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 1 {
			ok = true
			s.event(ctx, tx, accountID, "recovery_code_used", "")
		}
		return nil
	})
	return ok, err
}

// DisableTwoFactor needs the password and a current code (or recovery code).
func (s *Service) DisableTwoFactor(ctx context.Context, p auth.Principal, password, code string) error {
	if err := s.checkPassword(ctx, p.AccountID, password); err != nil {
		return err
	}
	ok, err := s.checkSecondFactor(ctx, p.AccountID, code)
	if err != nil {
		return err
	}
	if !ok {
		return errOTPInvalid
	}
	return db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `DELETE FROM totp_credentials WHERE account_id = $1`, p.AccountID); err != nil {
			return err
		}
		s.event(ctx, tx, p.AccountID, "two_factor_disabled", "")
		return nil
	})
}
