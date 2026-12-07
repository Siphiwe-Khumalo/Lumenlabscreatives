// Package identity owns accounts, usernames, password credentials, devices and sessions.
package identity

import (
	"context"
	"errors"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
)

// Service implements identity use cases. Safe for concurrent use.
type Service struct {
	pool       *pgxpool.Pool
	hasher     PasswordHasher
	pepperVer  int
	accessTTL  time.Duration
	refreshTTL time.Duration
	now        func() time.Time
	dummyHash  string // verified against on unknown usernames to equalise login timing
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
	ShowOnline bool `json:"show_online"`
}

// PublicUser is what other users may see.
type PublicUser struct {
	ID          uuid.UUID `json:"id"`
	Username    string    `json:"username"`
	DisplayName string    `json:"display_name"`
	Bio         string    `json:"bio"`
}

// RegisterInput is the registration request.
type RegisterInput struct {
	Username    string `json:"username"`
	Password    string `json:"password"`
	DisplayName string `json:"display_name"`
	Platform    string `json:"platform"`
}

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

// Register creates an account, its first device and a session.
func (s *Service) Register(ctx context.Context, in RegisterInput) (Tokens, error) {
	n := NormalizeUsername(in.Username)
	if err := ValidateUsername(n); err != nil {
		return Tokens{}, err
	}
	if err := ValidatePassword(in.Password); err != nil {
		return Tokens{}, err
	}
	dn, err := validateDisplayName(in.DisplayName)
	if err != nil {
		return Tokens{}, err
	}
	phc, err := s.hasher.Hash(in.Password)
	if err != nil {
		return Tokens{}, err
	}
	accountID := uuid.Must(uuid.NewV7())
	var out Tokens
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `INSERT INTO accounts (id, display_name) VALUES ($1, $2)`, accountID, dn); err != nil {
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
		out, err = s.createDeviceSession(ctx, tx, accountID, normPlatform(in.Platform))
		return err
	})
	return out, err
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

var errBadCredentials = &apperr.Error{Status: 401, Code: "invalid_credentials", Detail: "Username or password is incorrect"}

// Login verifies a password and creates a new device session.
func (s *Service) Login(ctx context.Context, username, password, platform string) (Tokens, error) {
	n := NormalizeUsername(username)
	var accountID uuid.UUID
	var phc string
	err := s.pool.QueryRow(ctx, `SELECT a.id, p.hash FROM usernames u
		JOIN accounts a ON a.id = u.account_id AND a.status = 'active'
		JOIN password_credentials p ON p.account_id = a.id
		WHERE u.normalized = $1 AND u.state = 'active'`, n).Scan(&accountID, &phc)
	if errors.Is(err, pgx.ErrNoRows) {
		_, _ = s.hasher.Verify(password, s.dummyHash) // equalise timing; no username enumeration
		return Tokens{}, errBadCredentials
	}
	if err != nil {
		return Tokens{}, err
	}
	ok, err := s.hasher.Verify(password, phc)
	if err != nil {
		return Tokens{}, err
	}
	if !ok {
		return Tokens{}, errBadCredentials
	}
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
		COALESCE((a.privacy->>'show_online')::boolean, true) FROM accounts a
		JOIN usernames u ON u.account_id = a.id AND u.state = 'active' WHERE a.id = $1`, p.AccountID).
		Scan(&pr.ID, &pr.Username, &pr.DisplayName, &pr.Bio, &pr.CreatedAt, &pr.ShowOnline)
	return pr, err
}

// ProfileUpdate holds optional profile changes.
type ProfileUpdate struct {
	DisplayName *string `json:"display_name"`
	Bio         *string `json:"bio"`
	ShowOnline  *bool   `json:"show_online"`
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
	if _, err := s.pool.Exec(ctx, `UPDATE accounts SET display_name = COALESCE($2, display_name), bio = COALESCE($3, bio),
		privacy = CASE WHEN $4::boolean IS NULL THEN privacy ELSE jsonb_set(privacy, '{show_online}', to_jsonb($4::boolean)) END,
		updated_at = now() WHERE id = $1`, p.AccountID, u.DisplayName, u.Bio, u.ShowOnline); err != nil {
		return Profile{}, err
	}
	return s.Me(ctx, p)
}

// UserByUsername returns a public profile.
func (s *Service) UserByUsername(ctx context.Context, raw string) (PublicUser, error) {
	var u PublicUser
	err := s.pool.QueryRow(ctx, `SELECT a.id, u.display_form, a.display_name, a.bio FROM usernames u
		JOIN accounts a ON a.id = u.account_id AND a.status = 'active'
		WHERE u.normalized = $1 AND u.state = 'active'`, NormalizeUsername(raw)).Scan(&u.ID, &u.Username, &u.DisplayName, &u.Bio)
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
	rows, err := s.pool.Query(ctx, `SELECT a.id, u.display_form, a.display_name, a.bio FROM usernames u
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
	rows, err := s.pool.Query(ctx, `SELECT a.id, COALESCE(u.display_form, ''), a.display_name, a.bio FROM accounts a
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
