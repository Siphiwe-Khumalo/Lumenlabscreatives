// Package identity owns accounts, usernames, password credentials, devices and sessions.
package identity

import (
	"context"
	"errors"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
	pmail "pingo/server/internal/mail"
)

// Service implements identity use cases. Safe for concurrent use.
type Service struct {
	// deferEmail: temporary launch mode — new accounts are activated without an email code.
	// Email ownership stays unverified; switch off (PINGO_EMAIL_VERIFICATION=required) once a
	// mail provider is configured. No code paths treat 'activated' emails as verified.
	deferEmail bool
	pool       *pgxpool.Pool
	hasher     PasswordHasher
	pepperVer  int
	accessTTL  time.Duration
	refreshTTL time.Duration
	now        func() time.Time
	dummyHash  string // verified against on unknown usernames to equalise login timing
	mailer     pmail.Sender
}

// NewService constructs the identity service.
func NewService(pool *pgxpool.Pool, h PasswordHasher, pepperVer int, accessTTL, refreshTTL time.Duration) *Service {
	dummy, _ := h.Hash("timing-equaliser-not-a-real-password")
	return &Service{pool: pool, hasher: h, pepperVer: pepperVer, accessTTL: accessTTL, refreshTTL: refreshTTL, now: time.Now, dummyHash: dummy}
}

// Tokens is returned on registration, login and refresh.
type Tokens struct {
	AccountID    uuid.UUID `json:"account_id"`
	DeviceID     uuid.UUID `json:"device_id"`
	AccessToken  string    `json:"access_token"`
	RefreshToken string    `json:"refresh_token"`
	ExpiresIn    int       `json:"expires_in"`
}

// Profile is the caller's own profile.
type Profile struct {
	ID          uuid.UUID `json:"id"`
	Username    string    `json:"username"`
	DisplayName string    `json:"display_name"`
	Bio         string    `json:"bio"`
	CreatedAt   time.Time `json:"created_at"`
	// ShowOnline: contacts may see when I'm online (reciprocal: off also hides theirs from me).
	ShowOnline   bool `json:"show_online"`
	ReadReceipts bool `json:"read_receipts"`
	// Owner-only account details.
	Email         string  `json:"email,omitempty"`
	EmailVerified bool    `json:"email_verified"`
	Verification  string  `json:"verification"`    // legacy | verified
	Phone         *string `json:"phone,omitempty"` // optional, unverified, never shown to others
	Avatar        *string `json:"avatar,omitempty"`
}

// PublicUser is what other users may see.
type PublicUser struct {
	ID          uuid.UUID `json:"id"`
	Username    string    `json:"username"`
	DisplayName string    `json:"display_name"`
	Bio         string    `json:"bio"`
	Avatar      *string   `json:"avatar,omitempty"` // "preset:<id>" | "att:<attachment id>"; absent = initials
}

// RegisterInput is the registration request.
type RegisterInput struct {
	Email       string `json:"email"`
	Username    string `json:"username"`
	Password    string `json:"password"`
	DisplayName string `json:"display_name"`
	Platform    string `json:"platform"`
}

// SetDeferredEmailVerification toggles the temporary activation-without-email mode.
func (s *Service) SetDeferredEmailVerification(on bool) { s.deferEmail = on }

// DeferredEmailVerification reports whether the temporary mode is on.
func (s *Service) DeferredEmailVerification() bool { return s.deferEmail }

func normPlatform(p string) string {
	switch p {
	case "ios", "android", "web", "desktop":
		return p
	}
	return "unknown"
}

func validateDisplayName(s string) (string, error) {
	s = strings.TrimSpace(s)
	if n := utf8.RuneCountInString(s); n < 1 || n > 64 {
		return "", &apperr.Error{Status: 422, Code: "invalid_display_name", Detail: "Display names are 1–64 characters."}
	}
	return s, nil
}

// UsernameAvailable reports availability without revealing whether a name is held or reserved.
func (s *Service) UsernameAvailable(ctx context.Context, raw string) (bool, error) {
	n := NormalizeUsername(raw)
	if err := ValidateUsername(n); err != nil {
		if ae, ok := apperr.As(err); ok && ae.Code == "username_unavailable" {
			return false, nil
		}
		return false, err
	}
	var exists bool
	err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM usernames WHERE normalized = $1)`, n).Scan(&exists)
	return !exists, err
}

// Register creates a pending account and emails a verification code. The account cannot sign
// in until VerifyEmail succeeds.
func (s *Service) Register(ctx context.Context, in RegisterInput) (Pending, error) {
	email, err := NormalizeEmail(in.Email)
	if err != nil {
		return Pending{}, err
	}
	n := NormalizeUsername(in.Username)
	if err := ValidateUsername(n); err != nil {
		return Pending{}, err
	}
	if err := ValidatePassword(in.Password); err != nil {
		return Pending{}, err
	}
	dn, err := validateDisplayName(in.DisplayName)
	if err != nil {
		return Pending{}, err
	}
	phc, err := s.hasher.Hash(in.Password)
	if err != nil {
		return Pending{}, err
	}
	accountID := uuid.Must(uuid.NewV7())
	var activated *Tokens
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		state := "pending"
		if s.deferEmail {
			state = "activated" // usable now; the email itself remains unverified
		}
		if _, err := tx.Exec(ctx, `INSERT INTO accounts (id, display_name, verification, privacy) VALUES ($1, $2, $3, '{"show_online": false, "read_receipts": false}')`, accountID, dn, state); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO usernames (normalized, display_form, account_id, state) VALUES ($1, $2, $3, 'active')`,
			n, strings.TrimSpace(in.Username), accountID); err != nil {
			if db.IsUniqueViolation(err, "usernames_pkey") {
				return apperr.Conflict("username_taken", "That username is already taken")
			}
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO password_credentials (account_id, hash, pepper_ver) VALUES ($1, $2, $3)`,
			accountID, phc, s.pepperVer); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO account_emails (account_id, normalized) VALUES ($1, $2)`, accountID, email); err != nil {
			if db.IsUniqueViolation(err, "account_emails_normalized_key") {
				return apperr.Conflict("email_taken", "An account with that email already exists. Try logging in or resetting your password")
			}
			return err
		}
		if s.deferEmail {
			s.event(ctx, tx, accountID, "account_activated_email_unverified", normPlatform(in.Platform))
			t, err := s.createDeviceSession(ctx, tx, accountID, normPlatform(in.Platform))
			activated = &t
			return err
		}
		return s.issueCode(ctx, tx, accountID, "verify", email)
	})
	if err != nil {
		return Pending{}, err
	}
	if activated != nil {
		return Pending{AccountID: accountID, Status: "activated", Email: MaskEmail(email), EmailVerified: false, Tokens: activated}, nil
	}
	return Pending{AccountID: accountID, Status: "pending_verification", Email: MaskEmail(email)}, nil
}

func (s *Service) createDeviceSession(ctx context.Context, tx pgx.Tx, accountID uuid.UUID, platform string) (Tokens, error) {
	deviceID := uuid.Must(uuid.NewV7())
	if _, err := tx.Exec(ctx, `INSERT INTO devices (id, account_id, platform, last_seen_at) VALUES ($1, $2, $3, now())`,
		deviceID, accountID, platform); err != nil {
		return Tokens{}, err
	}
	access, accessHash := newToken()
	refresh, refreshHash := newToken()
	now := s.now()
	if _, err := tx.Exec(ctx, `INSERT INTO sessions (id, device_id, access_hash, access_expires_at, refresh_hash, refresh_expires_at)
		VALUES ($1, $2, $3, $4, $5, $6)`, uuid.Must(uuid.NewV7()), deviceID, accessHash, now.Add(s.accessTTL), refreshHash, now.Add(s.refreshTTL)); err != nil {
		return Tokens{}, err
	}
	return Tokens{AccountID: accountID, DeviceID: deviceID, AccessToken: access, RefreshToken: refresh, ExpiresIn: int(s.accessTTL.Seconds())}, nil
}

var errRefreshNotFound = errors.New("refresh token not found")

var errBadCredentials = &apperr.Error{Status: 401, Code: "invalid_credentials", Detail: "Username, email or password is incorrect"}

// Login verifies a password (identifier = username or email) and creates a device session.
func (s *Service) Login(ctx context.Context, username, password, platform, otp string) (Tokens, error) {
	var accountID uuid.UUID
	var phc, verification string
	var err error
	if strings.Contains(username, "@") && !strings.HasPrefix(strings.TrimSpace(username), "@") {
		email, _ := NormalizeEmail(username)
		err = s.pool.QueryRow(ctx, `SELECT a.id, p.hash, a.verification FROM account_emails e
			JOIN accounts a ON a.id = e.account_id AND a.status = 'active'
			JOIN password_credentials p ON p.account_id = a.id
			WHERE e.normalized = $1`, email).Scan(&accountID, &phc, &verification)
	} else {
		err = s.pool.QueryRow(ctx, `SELECT a.id, p.hash, a.verification FROM usernames u
			JOIN accounts a ON a.id = u.account_id AND a.status = 'active'
			JOIN password_credentials p ON p.account_id = a.id
			WHERE u.normalized = $1 AND u.state = 'active'`, NormalizeUsername(username)).Scan(&accountID, &phc, &verification)
	}
	if errors.Is(err, pgx.ErrNoRows) {
		_, _ = s.hasher.Verify(password, s.dummyHash) // equalise timing; no username enumeration
		return Tokens{}, errBadCredentials
	}
	if err != nil {
		return Tokens{}, err
	}
	if locked, lerr := s.loginLocked(ctx, accountID); lerr != nil {
		return Tokens{}, lerr
	} else if locked {
		_, _ = s.hasher.Verify(password, s.dummyHash) // same cost as a real attempt
		return Tokens{}, apperr.RateLimited()
	}
	ok, err := s.hasher.Verify(password, phc)
	if err != nil {
		return Tokens{}, err
	}
	if !ok {
		s.event(ctx, s.pool, accountID, "login_failed", normPlatform(platform))
		return Tokens{}, errBadCredentials
	}
	if verification == "pending" {
		return Tokens{}, &apperr.Error{Status: 403, Code: "email_unverified", Detail: "Verify your email to finish creating your account"}
	}
	if on, terr := s.TwoFactorEnabled(ctx, accountID); terr != nil {
		return Tokens{}, terr
	} else if on {
		if strings.TrimSpace(otp) == "" {
			return Tokens{}, errOTPRequired // password was right; ask for the code (not counted as a failure)
		}
		good, cerr := s.checkSecondFactor(ctx, accountID, otp)
		if cerr != nil {
			return Tokens{}, cerr
		}
		if !good {
			s.event(ctx, s.pool, accountID, "login_failed", normPlatform(platform))
			return Tokens{}, errOTPInvalid
		}
	}
	s.event(ctx, s.pool, accountID, "login", normPlatform(platform))
	var out Tokens
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		out, err = s.createDeviceSession(ctx, tx, accountID, normPlatform(platform))
		return err
	})
	return out, err
}

// Refresh rotates both tokens. Presenting an already-rotated refresh token is treated as
// theft: the whole session is revoked (ADR-015 reuse detection).
func (s *Service) Refresh(ctx context.Context, refreshToken string) (Tokens, error) {
	h := hashToken(refreshToken)
	var out Tokens
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		var sessionID, deviceID, accountID uuid.UUID
		err := tx.QueryRow(ctx, `SELECT s.id, d.id, d.account_id FROM sessions s
			JOIN devices d ON d.id = s.device_id AND d.status = 'active'
			JOIN accounts a ON a.id = d.account_id AND a.status = 'active'
			WHERE s.refresh_hash = $1 AND s.revoked_at IS NULL AND s.refresh_expires_at > now()
			FOR UPDATE OF s`, h).Scan(&sessionID, &deviceID, &accountID)
		if errors.Is(err, pgx.ErrNoRows) {
			return errRefreshNotFound
		}
		if err != nil {
			return err
		}
		access, accessHash := newToken()
		refresh, refreshHash := newToken()
		now := s.now()
		if _, err := tx.Exec(ctx, `UPDATE sessions SET access_hash = $2, access_expires_at = $3, prev_refresh_hash = refresh_hash,
			refresh_hash = $4, refresh_expires_at = $5 WHERE id = $1`, sessionID, accessHash, now.Add(s.accessTTL), refreshHash, now.Add(s.refreshTTL)); err != nil {
			return err
		}
		out = Tokens{AccountID: accountID, DeviceID: deviceID, AccessToken: access, RefreshToken: refresh, ExpiresIn: int(s.accessTTL.Seconds())}
		return nil
	})
	if errors.Is(err, errRefreshNotFound) {
		// Either unknown/expired, or reuse of an already-rotated token. Reuse means the token was
		// copied: revoke the session it belonged to (outside the rolled-back transaction).
		if _, rerr := s.pool.Exec(ctx, `UPDATE sessions SET revoked_at = now() WHERE prev_refresh_hash = $1 AND revoked_at IS NULL`, h); rerr != nil {
			return Tokens{}, rerr
		}
		return Tokens{}, apperr.Unauthenticated("Refresh token is invalid or expired")
	}
	return out, err
}

// Authenticate implements auth.Authenticator.
func (s *Service) Authenticate(ctx context.Context, accessToken string) (auth.Principal, error) {
	var p auth.Principal
	err := s.pool.QueryRow(ctx, `SELECT s.id, d.id, d.account_id FROM sessions s
		JOIN devices d ON d.id = s.device_id AND d.status = 'active'
		JOIN accounts a ON a.id = d.account_id AND a.status = 'active'
		WHERE s.access_hash = $1 AND s.revoked_at IS NULL AND s.access_expires_at > now()`, hashToken(accessToken)).
		Scan(&p.SessionID, &p.DeviceID, &p.AccountID)
	if errors.Is(err, pgx.ErrNoRows) {
		return p, apperr.Unauthenticated("Access token is invalid or expired")
	}
	return p, err
}

// Logout revokes the caller's session.
func (s *Service) Logout(ctx context.Context, p auth.Principal) error {
	_, err := s.pool.Exec(ctx, `UPDATE sessions SET revoked_at = now() WHERE id = $1`, p.SessionID)
	return err
}

// Me returns the caller's profile.
func (s *Service) Me(ctx context.Context, p auth.Principal) (Profile, error) {
	var pr Profile
	err := s.pool.QueryRow(ctx, `SELECT a.id, u.display_form, a.display_name, a.bio, a.created_at,
		COALESCE((a.privacy->>'show_online')::boolean, true), COALESCE((a.privacy->>'read_receipts')::boolean, true), COALESCE(e.normalized, ''), e.verified_at IS NOT NULL, a.verification, a.phone, a.avatar
		FROM accounts a JOIN usernames u ON u.account_id = a.id AND u.state = 'active'
		LEFT JOIN account_emails e ON e.account_id = a.id WHERE a.id = $1`, p.AccountID).
		Scan(&pr.ID, &pr.Username, &pr.DisplayName, &pr.Bio, &pr.CreatedAt, &pr.ShowOnline, &pr.ReadReceipts, &pr.Email, &pr.EmailVerified, &pr.Verification, &pr.Phone, &pr.Avatar)
	return pr, err
}

// ProfileUpdate holds optional profile changes.
type ProfileUpdate struct {
	DisplayName  *string `json:"display_name"`
	Bio          *string `json:"bio"`
	ShowOnline   *bool   `json:"show_online"`
	ReadReceipts *bool   `json:"read_receipts"`
	Phone        *string `json:"phone"`  // "" removes it
	Avatar       *string `json:"avatar"` // "preset:<id>", "att:<id>" or "" (initials)
}

// UpdateProfile applies changes and returns the new profile.
func (s *Service) UpdateProfile(ctx context.Context, p auth.Principal, u ProfileUpdate) (Profile, error) {
	if u.DisplayName != nil {
		dn, err := validateDisplayName(*u.DisplayName)
		if err != nil {
			return Profile{}, err
		}
		u.DisplayName = &dn
	}
	if u.Bio != nil {
		b := strings.TrimSpace(*u.Bio)
		if utf8.RuneCountInString(b) > 160 {
			return Profile{}, &apperr.Error{Status: 422, Code: "invalid_bio", Detail: "Bios are at most 160 characters."}
		}
		u.Bio = &b
	}
	if u.Avatar != nil {
		av := strings.TrimSpace(*u.Avatar)
		switch {
		case av == "":
		case presetRe.MatchString(av):
		case strings.HasPrefix(av, "att:"):
			id, err := uuid.Parse(strings.TrimPrefix(av, "att:"))
			var ok bool
			if err == nil {
				err = s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM attachments WHERE id = $1 AND uploader_account_id = $2
					AND purpose = 'profile' AND kind = 'image' AND deleted_at IS NULL)`, id, p.AccountID).Scan(&ok)
			}
			if err != nil || !ok {
				return Profile{}, apperr.Invalid("invalid_avatar", "Upload the photo first")
			}
		default:
			return Profile{}, apperr.Invalid("invalid_avatar", "Unknown avatar")
		}
		if _, err := s.pool.Exec(ctx, `UPDATE accounts SET avatar = NULLIF($2, '') WHERE id = $1`, p.AccountID, av); err != nil {
			return Profile{}, err
		}
	}
	if u.Phone != nil {
		ph := strings.ReplaceAll(strings.ReplaceAll(strings.TrimSpace(*u.Phone), " ", ""), "-", "")
		if ph != "" && !phoneRe.MatchString(ph) {
			return Profile{}, apperr.Invalid("invalid_phone", "Use international format, e.g. +27821234567")
		}
		if _, err := s.pool.Exec(ctx, `UPDATE accounts SET phone = NULLIF($2, '') WHERE id = $1`, p.AccountID, ph); err != nil {
			return Profile{}, err
		}
	}
	if _, err := s.pool.Exec(ctx, `UPDATE accounts SET display_name = COALESCE($2, display_name), bio = COALESCE($3, bio),
		privacy = privacy || jsonb_strip_nulls(jsonb_build_object('show_online', $4::boolean, 'read_receipts', $5::boolean)),
		updated_at = now() WHERE id = $1`, p.AccountID, u.DisplayName, u.Bio, u.ShowOnline, u.ReadReceipts); err != nil {
		return Profile{}, err
	}
	return s.Me(ctx, p)
}

// UserByUsername returns a public profile.
func (s *Service) UserByUsername(ctx context.Context, raw string) (PublicUser, error) {
	var u PublicUser
	err := s.pool.QueryRow(ctx, `SELECT a.id, u.display_form, a.display_name, a.bio, a.avatar FROM usernames u
		JOIN accounts a ON a.id = u.account_id AND a.status = 'active'
		WHERE u.normalized = $1 AND u.state = 'active'`, NormalizeUsername(raw)).Scan(&u.ID, &u.Username, &u.DisplayName, &u.Bio, &u.Avatar)
	if errors.Is(err, pgx.ErrNoRows) {
		return u, apperr.NotFound("No user with that username")
	}
	return u, err
}

// SearchUsers does a username-prefix search (discovery is by username only; no ranking, PRD §1).
func (s *Service) SearchUsers(ctx context.Context, p auth.Principal, q string, limit int) ([]PublicUser, error) {
	q = strings.TrimPrefix(NormalizeUsername(q), "@")
	if len(q) < 2 {
		return []PublicUser{}, nil
	}
	for _, r := range q {
		if !(r >= 'a' && r <= 'z' || r >= '0' && r <= '9' || r == '_' || r == '.') {
			return []PublicUser{}, nil
		}
	}
	pattern := strings.ReplaceAll(q, "_", `\_`) + "%"
	rows, err := s.pool.Query(ctx, `SELECT a.id, u.display_form, a.display_name, a.bio, a.avatar FROM usernames u
		JOIN accounts a ON a.id = u.account_id AND a.status = 'active'
		WHERE u.state = 'active' AND u.normalized LIKE $1 ESCAPE '\' AND a.id <> $2
		ORDER BY length(u.normalized), u.normalized LIMIT $3`, pattern, p.AccountID, limit)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowToStructByPos[PublicUser])
}

// UsersByID returns public profiles of active accounts (missing or deleted accounts are omitted).
func (s *Service) UsersByID(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]PublicUser, error) {
	out := map[uuid.UUID]PublicUser{}
	if len(ids) == 0 {
		return out, nil
	}
	rows, err := s.pool.Query(ctx, `SELECT a.id, COALESCE(u.display_form, ''), a.display_name, a.bio, a.avatar FROM accounts a
		LEFT JOIN usernames u ON u.account_id = a.id AND u.state = 'active'
		WHERE a.id = ANY($1) AND a.status = 'active'`, ids)
	if err != nil {
		return nil, err
	}
	users, err := pgx.CollectRows(rows, pgx.RowToStructByPos[PublicUser])
	for _, u := range users {
		out[u.ID] = u
	}
	return out, err
}

// OnlineHidden returns which of the accounts have turned off "show when I'm online".
func (s *Service) OnlineHidden(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]bool, error) {
	out := map[uuid.UUID]bool{}
	if len(ids) == 0 {
		return out, nil
	}
	rows, err := s.pool.Query(ctx, `SELECT id FROM accounts WHERE id = ANY($1) AND (privacy->>'show_online')::boolean IS FALSE`, ids)
	if err != nil {
		return nil, err
	}
	hidden, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	for _, id := range hidden {
		out[id] = true
	}
	return out, err
}

var presetRe = regexp.MustCompile(`^preset:(sketch|portraits|peeps|playful)-[1-8]$`)

var phoneRe = regexp.MustCompile(`^\+[1-9][0-9]{6,14}$`)

// CanViewProfilePhoto: profile photos are visible to signed-in users while they are someone's
// current avatar (profile visibility follows the public profile).
func (s *Service) CanViewProfilePhoto(ctx context.Context, viewer, attachmentID uuid.UUID) (bool, error) {
	var ok bool
	err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM accounts WHERE avatar = 'att:' || $1::text AND status = 'active')`, attachmentID).Scan(&ok)
	return ok, err
}
