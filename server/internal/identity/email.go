package identity

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/binary"
	"errors"
	"fmt"
	"net/mail"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
	pmail "pingo/server/internal/mail"
)

// Email verification, password recovery and email change (replaces SMS OTP; zero budget).
//
// Codes: 6 random digits, single use, valid 15 minutes, max 5 guesses, stored only as a hash.
// Sends are limited per account (60 s cooldown, 10 per day). Public endpoints never reveal
// whether an email is registered.

const (
	codeTTL      = 15 * time.Minute
	sendCooldown = 60 * time.Second
	sendsPerDay  = 10
)

// SetMailer configures email delivery.
func (s *Service) SetMailer(m pmail.Sender) { s.mailer = m }

// NormalizeEmail validates and lower-cases an email address.
func NormalizeEmail(raw string) (string, error) {
	e := strings.ToLower(strings.TrimSpace(raw))
	a, err := mail.ParseAddress(e)
	if err != nil || a.Address != e || len(e) > 254 || !strings.Contains(e[strings.LastIndex(e, "@")+1:], ".") {
		return "", apperr.Invalid("invalid_email", "Enter a valid email address")
	}
	return e, nil
}

// MaskEmail shows enough of an address to recognise it: s•••@gmail.com.
func MaskEmail(e string) string {
	at := strings.LastIndex(e, "@")
	if at < 1 {
		return "•••"
	}
	return e[:1] + "•••" + e[at:]
}

func codeHash(id uuid.UUID, code string) []byte {
	h := sha256.Sum256(append(id[:], code...))
	return h[:]
}

func newCode() string {
	var b [4]byte
	_, _ = rand.Read(b[:])
	return fmt.Sprintf("%06d", binary.BigEndian.Uint32(b[:])%1_000_000)
}

var errCodeInvalid = apperr.Invalid("invalid_code", "That code is incorrect or has expired")

// issueCode creates a code (respecting send limits) and emails it.
func (s *Service) issueCode(ctx context.Context, q db.Querier, accountID uuid.UUID, purpose, email string) error {
	var last *time.Time
	var today int
	if err := q.QueryRow(ctx, `SELECT max(created_at) FILTER (WHERE purpose = $2), count(*) FILTER (WHERE created_at > now() - interval '1 day')
		FROM email_codes WHERE account_id = $1`, accountID, purpose).Scan(&last, &today); err != nil {
		return err
	}
	if last != nil && s.now().Sub(*last) < sendCooldown {
		return &apperr.Error{Status: 429, Code: "resend_cooldown", Detail: "Please wait a minute before requesting another code", Retryable: "after"}
	}
	if today >= sendsPerDay {
		return &apperr.Error{Status: 429, Code: "too_many_codes", Detail: "Too many codes today. Try again tomorrow", Retryable: "after"}
	}
	// A new code replaces any earlier one for the same purpose.
	if _, err := q.Exec(ctx, `UPDATE email_codes SET consumed_at = now() WHERE account_id = $1 AND purpose = $2 AND consumed_at IS NULL`, accountID, purpose); err != nil {
		return err
	}
	id := uuid.Must(uuid.NewV7())
	code := newCode()
	if _, err := q.Exec(ctx, `INSERT INTO email_codes (id, account_id, purpose, email, code_hash, expires_at) VALUES ($1, $2, $3, $4, $5, $6)`,
		id, accountID, purpose, email, codeHash(id, code), s.now().Add(codeTTL)); err != nil {
		return err
	}
	subject, intro := map[string][2]string{
		"verify": {"Your Pingo verification code", "Welcome to Pingo! Use this code to verify your email address:"},
		"reset":  {"Reset your Pingo password", "Use this code to reset your Pingo password:"},
		"change": {"Confirm your new email for Pingo", "Use this code to confirm this as your Pingo email address:"},
	}[purpose][0], map[string]string{
		"verify": "Welcome to Pingo! Use this code to verify your email address:",
		"reset":  "Use this code to reset your Pingo password:",
		"change": "Use this code to confirm this as your Pingo email address:",
	}[purpose]
	text := fmt.Sprintf("%s\n\n    %s\n\nIt expires in 15 minutes. If you didn't ask for this, you can ignore this email.\n\n— Pingo", intro, code)
	if s.mailer == nil {
		return &apperr.Error{Status: 503, Code: "email_unavailable", Detail: "Email isn't set up on this server yet"}
	}
	if err := s.mailer.Send(ctx, pmail.Message{To: email, Subject: subject, Text: text}); err != nil {
		return &apperr.Error{Status: 503, Code: "email_unavailable", Detail: "We couldn't send the email right now. Try again shortly", Retryable: "yes"}
	}
	return nil
}

// checkCode verifies and consumes the newest unexpired code for (email, purpose) in its own
// short transaction, so a wrong guess is always counted (and nothing waits on its own lock).
func (s *Service) checkCode(ctx context.Context, email, purpose, code string) (uuid.UUID, error) {
	var accountID uuid.UUID
	var wrong bool
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		var id uuid.UUID
		var hash []byte
		var attempts int
		err := tx.QueryRow(ctx, `SELECT id, account_id, code_hash, attempts FROM email_codes
			WHERE email = $1 AND purpose = $2 AND consumed_at IS NULL AND expires_at > now()
			ORDER BY created_at DESC LIMIT 1 FOR UPDATE`, email, purpose).Scan(&id, &accountID, &hash, &attempts)
		if errors.Is(err, pgx.ErrNoRows) {
			return errCodeInvalid
		}
		if err != nil {
			return err
		}
		if attempts >= 5 {
			return &apperr.Error{Status: 429, Code: "too_many_attempts", Detail: "Too many wrong codes. Request a new one"}
		}
		if subtle.ConstantTimeCompare(hash, codeHash(id, strings.TrimSpace(code))) != 1 {
			wrong = true
			_, err := tx.Exec(ctx, `UPDATE email_codes SET attempts = attempts + 1 WHERE id = $1`, id)
			return err // commit the counted attempt
		}
		_, err = tx.Exec(ctx, `UPDATE email_codes SET consumed_at = now() WHERE id = $1`, id)
		return err
	})
	if err == nil && wrong {
		err = errCodeInvalid
	}
	return accountID, err
}

func (s *Service) event(ctx context.Context, q db.Querier, accountID uuid.UUID, kind, platform string) {
	_, _ = q.Exec(ctx, `INSERT INTO security_events (account_id, kind, platform) VALUES ($1, $2, NULLIF($3, ''))`, accountID, kind, platform)
}

// Pending is the response to registration: the account exists but cannot sign in until the
// email is verified.
type Pending struct {
	AccountID     uuid.UUID `json:"account_id"`
	Status        string    `json:"status"` // "pending_verification" | "activated" (temporary mode)
	Email         string    `json:"email"`  // masked
	EmailVerified bool      `json:"email_verified"`
	Tokens        *Tokens   `json:"tokens,omitempty"` // only for "activated": the device is signed in
}

// VerifyEmail confirms a registration code and signs the device in.
func (s *Service) VerifyEmail(ctx context.Context, rawEmail, code, platform string) (Tokens, error) {
	email, err := NormalizeEmail(rawEmail)
	if err != nil {
		return Tokens{}, err
	}
	var out Tokens
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		acc, err := s.checkCode(ctx, email, "verify", code)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE account_emails SET verified_at = now() WHERE account_id = $1 AND normalized = $2`, acc, email); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE accounts SET verification = 'verified' WHERE id = $1`, acc); err != nil {
			return err
		}
		s.event(ctx, tx, acc, "email_verified", normPlatform(platform))
		out, err = s.createDeviceSession(ctx, tx, acc, normPlatform(platform))
		return err
	})
	return out, err
}

// ResendVerification re-sends a registration code. Always succeeds publicly.
func (s *Service) ResendVerification(ctx context.Context, rawEmail string) error {
	email, err := NormalizeEmail(rawEmail)
	if err != nil {
		return err
	}
	var acc uuid.UUID
	err = s.pool.QueryRow(ctx, `SELECT a.id FROM account_emails e JOIN accounts a ON a.id = e.account_id
		WHERE e.normalized = $1 AND a.verification = 'pending'`, email).Scan(&acc)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	return s.issueCode(ctx, s.pool, acc, "verify", email)
}

// ForgotPassword emails a reset code if the address belongs to an account. Always succeeds
// publicly (no account enumeration), except for rate limits.
func (s *Service) ForgotPassword(ctx context.Context, rawEmail string) error {
	if s.mailer == nil { // same answer for every address: reveals nothing about accounts
		return &apperr.Error{Status: 503, Code: "email_unavailable", Detail: "Password reset by email isn't available yet. If you're signed in, you can change your password in Profile"}
	}
	email, err := NormalizeEmail(rawEmail)
	if err != nil {
		return err
	}
	var acc uuid.UUID
	err = s.pool.QueryRow(ctx, `SELECT a.id FROM account_emails e JOIN accounts a ON a.id = e.account_id AND a.status = 'active'
		WHERE e.normalized = $1 AND e.verified_at IS NOT NULL`, email).Scan(&acc)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	if err := s.issueCode(ctx, s.pool, acc, "reset", email); err != nil {
		var ae *apperr.Error
		if errors.As(err, &ae) && ae.Status == 429 {
			return nil // don't reveal that the address exists
		}
		return err
	}
	return nil
}

// ResetPassword sets a new password with a reset code and signs out every device.
func (s *Service) ResetPassword(ctx context.Context, rawEmail, code, newPassword string) error {
	email, err := NormalizeEmail(rawEmail)
	if err != nil {
		return err
	}
	if err := ValidatePassword(newPassword); err != nil {
		return err
	}
	phc, err := s.hasher.Hash(newPassword)
	if err != nil {
		return err
	}
	return db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		acc, err := s.checkCode(ctx, email, "reset", code)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE password_credentials SET hash = $2, pepper_ver = $3, updated_at = now() WHERE account_id = $1`, acc, phc, s.pepperVer); err != nil {
			return err
		}
		if err := revokeSessions(ctx, tx, acc, uuid.Nil); err != nil {
			return err
		}
		s.event(ctx, tx, acc, "password_reset", "")
		return nil
	})
}

func revokeSessions(ctx context.Context, q db.Querier, acc, keep uuid.UUID) error {
	_, err := q.Exec(ctx, `UPDATE sessions SET revoked_at = now() WHERE revoked_at IS NULL AND id <> $2
		AND device_id IN (SELECT id FROM devices WHERE account_id = $1)`, acc, keep)
	return err
}

// ChangePassword requires the current password; other devices are signed out.
func (s *Service) ChangePassword(ctx context.Context, p auth.Principal, current, next string) error {
	if err := s.checkPassword(ctx, p.AccountID, current); err != nil {
		return err
	}
	if err := ValidatePassword(next); err != nil {
		return err
	}
	phc, err := s.hasher.Hash(next)
	if err != nil {
		return err
	}
	return db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE password_credentials SET hash = $2, pepper_ver = $3, updated_at = now() WHERE account_id = $1`, p.AccountID, phc, s.pepperVer); err != nil {
			return err
		}
		s.event(ctx, tx, p.AccountID, "password_changed", "")
		return revokeSessions(ctx, tx, p.AccountID, p.SessionID)
	})
}

func (s *Service) checkPassword(ctx context.Context, acc uuid.UUID, pw string) error {
	var phc string
	if err := s.pool.QueryRow(ctx, `SELECT hash FROM password_credentials WHERE account_id = $1`, acc).Scan(&phc); err != nil {
		return err
	}
	ok, err := s.hasher.Verify(pw, phc)
	if err != nil {
		return err
	}
	if !ok {
		return &apperr.Error{Status: 403, Code: "wrong_password", Detail: "Your current password is incorrect"}
	}
	return nil
}

// RequestEmailChange sends a code to the new address (also how legacy accounts add an email).
func (s *Service) RequestEmailChange(ctx context.Context, p auth.Principal, rawEmail, password string) error {
	email, err := NormalizeEmail(rawEmail)
	if err != nil {
		return err
	}
	if err := s.checkPassword(ctx, p.AccountID, password); err != nil {
		return err
	}
	var taken bool
	if err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM account_emails WHERE normalized = $1 AND account_id <> $2)`, email, p.AccountID).Scan(&taken); err != nil {
		return err
	}
	if taken {
		return apperr.Conflict("email_taken", "That email is used by another account")
	}
	return s.issueCode(ctx, s.pool, p.AccountID, "change", email)
}

// ConfirmEmailChange applies the new address; the old one (if any) is told about the change.
func (s *Service) ConfirmEmailChange(ctx context.Context, p auth.Principal, rawEmail, code string) error {
	email, err := NormalizeEmail(rawEmail)
	if err != nil {
		return err
	}
	var old string
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		acc, err := s.checkCode(ctx, email, "change", code)
		if err != nil {
			return err
		}
		if acc != p.AccountID {
			return errCodeInvalid
		}
		_ = tx.QueryRow(ctx, `SELECT normalized FROM account_emails WHERE account_id = $1`, acc).Scan(&old)
		if _, err := tx.Exec(ctx, `INSERT INTO account_emails (account_id, normalized, verified_at) VALUES ($1, $2, now())
			ON CONFLICT (account_id) DO UPDATE SET normalized = EXCLUDED.normalized, verified_at = now()`, acc, email); err != nil {
			if db.IsUniqueViolation(err, "account_emails_normalized_key") {
				return apperr.Conflict("email_taken", "That email is used by another account")
			}
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE accounts SET verification = 'verified' WHERE id = $1`, acc); err != nil {
			return err
		}
		s.event(ctx, tx, acc, "email_changed", "")
		return nil
	})
	if err == nil && old != "" && old != email && s.mailer != nil {
		_ = s.mailer.Send(ctx, pmail.Message{To: old, Subject: "Your Pingo email was changed",
			Text: "The email address on your Pingo account was changed to " + MaskEmail(email) + ".\n\nIf this wasn't you, reset your password right away.\n\n— Pingo"})
	}
	return err
}

// PurgeUnverified deletes registrations whose email was never verified within 48 hours, freeing
// the username and address.
func (s *Service) PurgeUnverified(ctx context.Context) (int64, error) {
	tag, err := s.pool.Exec(ctx, `DELETE FROM accounts WHERE verification = 'pending' AND created_at < now() - interval '48 hours'`)
	return tag.RowsAffected(), err
}
