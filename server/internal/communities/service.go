// Package communities implements public and private communities (Phase 4C): discovery, joining
// (open / approval / invite), roles, channels and announcement channels, moderation (remove,
// ban, reports) and an audit log. Channel messages are handled by the conversations module.
//
// Public communities are discoverable and their channels are readable by anyone who joins, so
// they are NOT end-to-end encrypted by design (ADR-012); the app labels them so.
package communities

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/db"
	"pingo/server/internal/identity"
)

// Channels is implemented by conversations.Service.
type Channels interface {
	CreateChannel(ctx context.Context, tx pgx.Tx, title, postPolicy string, creator uuid.UUID, members map[uuid.UUID]string) (uuid.UUID, error)
	SetChannelMember(ctx context.Context, tx pgx.Tx, convIDs []uuid.UUID, accountID uuid.UUID, communityRole string, active bool) error
	ChannelsChanged(convIDs, accountIDs []uuid.UUID)
}

// Users is implemented by identity.Service.
type Users interface {
	UsersByID(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]identity.PublicUser, error)
}

// Notifier delivers real-time events.
// FeatureFlags is the remote kill switch (appconfig); nil = everything on.
type FeatureFlags interface {
	FeatureGuard(ctx context.Context, account uuid.UUID, key string) error
}

type Notifier interface {
	Notify(accountIDs []uuid.UUID, event any)
}

// Service is the communities module.
type Service struct {
	Flags    FeatureFlags
	pool     *pgxpool.Pool
	channels Channels
	users    Users
	notify   Notifier
}

// NewService constructs the service.
func NewService(pool *pgxpool.Pool, c Channels, u Users, n Notifier) *Service {
	return &Service{pool: pool, channels: c, users: u, notify: n}
}

var (
	handleRe  = regexp.MustCompile(`^[a-z0-9_]{3,30}$`)
	channelRe = regexp.MustCompile(`^[a-z0-9-]{1,32}$`)
	errNF     = apperr.NotFound("Community not found")
)

func rank(role string) int {
	switch role {
	case "owner":
		return 3
	case "admin":
		return 2
	case "moderator":
		return 1
	}
	return 0
}

// Community is what a viewer sees.
type Community struct {
	ID          uuid.UUID  `json:"id"`
	Handle      string     `json:"handle"`
	Name        string     `json:"name"`
	Description string     `json:"description"`
	Visibility  string     `json:"visibility"` // public | private
	JoinMode    string     `json:"join_mode"`  // open | request | invite
	AvatarID    *uuid.UUID `json:"avatar_attachment_id,omitempty"`
	MemberCount int        `json:"member_count"`      // a plain number (FR-COM-09), never a ranking
	MyRole      string     `json:"my_role,omitempty"` // owner | admin | moderator | member
	MyState     string     `json:"my_state,omitempty"`
	Channels    []Channel  `json:"channels,omitempty"`
	OpenReports int        `json:"open_reports,omitempty"` // moderators only
	Requests    int        `json:"pending_requests,omitempty"`
}

// Channel is a community channel (its messages live in conversation ConversationID).
type Channel struct {
	ConversationID uuid.UUID `json:"conversation_id"`
	Name           string    `json:"name"`
	Kind           string    `json:"kind"` // text | announcement
}

type membership struct{ Role, State string }

func (s *Service) member(ctx context.Context, q db.Querier, cid, acc uuid.UUID, forUpdate bool) (membership, error) {
	sql := `SELECT role, state FROM community_members WHERE community_id = $1 AND account_id = $2`
	if forUpdate {
		sql += ` FOR UPDATE`
	}
	var m membership
	err := q.QueryRow(ctx, sql, cid, acc).Scan(&m.Role, &m.State)
	if errors.Is(err, pgx.ErrNoRows) {
		return membership{}, nil
	}
	return m, err
}

func (s *Service) channelIDs(ctx context.Context, q db.Querier, cid uuid.UUID) ([]uuid.UUID, error) {
	rows, err := q.Query(ctx, `SELECT conversation_id FROM community_channels WHERE community_id = $1`, cid)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

func (s *Service) activeMembers(ctx context.Context, q db.Querier, cid uuid.UUID) ([]uuid.UUID, error) {
	rows, err := q.Query(ctx, `SELECT account_id FROM community_members WHERE community_id = $1 AND state = 'active'`, cid)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

func audit(ctx context.Context, tx pgx.Tx, cid, actor uuid.UUID, action string, target *uuid.UUID) error {
	_, err := tx.Exec(ctx, `INSERT INTO community_audit (community_id, actor_id, action, target_id) VALUES ($1, $2, $3, $4)`, cid, actor, action, target)
	return err
}

func (s *Service) changed(ctx context.Context, cid uuid.UUID, extra ...uuid.UUID) {
	ids, _ := s.activeMembers(ctx, s.pool, cid)
	s.notify.Notify(append(ids, extra...), map[string]any{"type": "community.updated", "community_id": cid})
}

// CreateInput is a new community.
type CreateInput struct {
	Handle      string `json:"handle"`
	Name        string `json:"name"`
	Description string `json:"description"`
	Visibility  string `json:"visibility"`
	JoinMode    string `json:"join_mode"`
}

// Create makes a community with #general and #announcements; the creator is the owner.
func (s *Service) Create(ctx context.Context, p auth.Principal, in CreateInput) (Community, error) {
	if s.Flags != nil {
		if err := s.Flags.FeatureGuard(ctx, p.AccountID, "communities"); err != nil {
			return Community{}, err
		}
	}
	in.Handle = strings.ToLower(strings.TrimPrefix(strings.TrimSpace(in.Handle), "@"))
	in.Name = strings.TrimSpace(in.Name)
	in.Description = strings.TrimSpace(in.Description)
	switch {
	case !handleRe.MatchString(in.Handle):
		return Community{}, apperr.Invalid("invalid_handle", "Handles are 3–30 lowercase letters, digits or _")
	case in.Name == "" || utf8.RuneCountInString(in.Name) > 60:
		return Community{}, apperr.Invalid("invalid_name", "Names are 1–60 characters")
	case utf8.RuneCountInString(in.Description) > 500:
		return Community{}, apperr.Invalid("invalid_description", "Descriptions are at most 500 characters")
	case in.Visibility != "public" && in.Visibility != "private":
		return Community{}, apperr.Invalid("invalid_visibility", "visibility must be public or private")
	}
	if in.JoinMode == "" {
		in.JoinMode = map[string]string{"public": "open", "private": "invite"}[in.Visibility]
	}
	if in.JoinMode != "open" && in.JoinMode != "request" && in.JoinMode != "invite" || (in.Visibility == "private" && in.JoinMode == "open") {
		return Community{}, apperr.Invalid("invalid_join_mode", "Private communities need approval or an invite")
	}
	var owned int
	if err := s.pool.QueryRow(ctx, `SELECT count(*) FROM community_members WHERE account_id = $1 AND role = 'owner' AND state = 'active'`, p.AccountID).Scan(&owned); err != nil {
		return Community{}, err
	}
	if owned >= 10 {
		return Community{}, apperr.Invalid("too_many_communities", "You can own up to 10 communities")
	}
	id := uuid.Must(uuid.NewV7())
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `INSERT INTO communities (id, handle, name, description, visibility, join_mode, created_by) VALUES ($1, $2, $3, $4, $5, $6, $7)`,
			id, in.Handle, in.Name, in.Description, in.Visibility, in.JoinMode, p.AccountID); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO community_members (community_id, account_id, role, state) VALUES ($1, $2, 'owner', 'active')`, id, p.AccountID); err != nil {
			return err
		}
		owner := map[uuid.UUID]string{p.AccountID: "owner"}
		for i, ch := range []struct{ name, kind, policy string }{{"whats-happening", "board", "everyone"}, {"announcements", "announcement", "admins"}, {"general", "text", "everyone"}} {
			conv, err := s.channels.CreateChannel(ctx, tx, "#"+ch.name, ch.policy, p.AccountID, owner)
			if err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `INSERT INTO community_channels (conversation_id, community_id, name, kind, position) VALUES ($1, $2, $3, $4, $5)`,
				conv, id, ch.name, ch.kind, i); err != nil {
				return err
			}
		}
		return audit(ctx, tx, id, p.AccountID, "create", nil)
	})
	var pe *pgconn.PgError
	if errors.As(err, &pe) && pe.Code == "23505" {
		return Community{}, apperr.Conflict("handle_taken", "That handle is taken")
	}
	if err != nil {
		return Community{}, err
	}
	return s.Get(ctx, p, id)
}

const summaryCols = `c.id, c.handle, c.name, c.description, c.visibility, c.join_mode, c.avatar_attachment_id,
	(SELECT count(*) FROM community_members x WHERE x.community_id = c.id AND x.state = 'active')::int,
	COALESCE(me.role, ''), COALESCE(me.state, '')`

func scanSummary(r pgx.CollectableRow) (Community, error) {
	var c Community
	err := r.Scan(&c.ID, &c.Handle, &c.Name, &c.Description, &c.Visibility, &c.JoinMode, &c.AvatarID, &c.MemberCount, &c.MyRole, &c.MyState)
	if c.MyState != "active" {
		c.MyRole = ""
	}
	if c.MyState != "active" && c.MyState != "requested" {
		c.MyState = "" // left/removed/banned are not shown to the viewer as a state
	}
	return c, err
}

// Mine lists communities I belong to or have asked to join.
func (s *Service) Mine(ctx context.Context, p auth.Principal) ([]Community, error) {
	rows, err := s.pool.Query(ctx, `SELECT `+summaryCols+` FROM communities c
		JOIN community_members me ON me.community_id = c.id AND me.account_id = $1 AND me.state IN ('active','requested')
		ORDER BY c.name`, p.AccountID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, scanSummary)
}

// Discover searches public communities by name, handle or description. Results are ordered by
// how well the name matches, then alphabetically: no popularity ranking (ADR-016).
func (s *Service) Discover(ctx context.Context, p auth.Principal, q string) ([]Community, error) {
	q = strings.TrimSpace(strings.ToLower(q))
	if utf8.RuneCountInString(q) > 60 {
		return nil, apperr.Invalid("invalid_query", "Search is too long")
	}
	pattern := "%" + strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(q) + "%"
	rows, err := s.pool.Query(ctx, `SELECT `+summaryCols+` FROM communities c
		LEFT JOIN community_members me ON me.community_id = c.id AND me.account_id = $1
		WHERE c.visibility = 'public' AND (me.state IS NULL OR me.state <> 'banned')
		  AND (lower(c.name) LIKE $2 OR c.handle LIKE $2 OR lower(c.description) LIKE $2)
		ORDER BY (lower(c.name) LIKE $3) DESC, lower(c.name) LIMIT 50`, p.AccountID, pattern, strings.TrimSuffix(pattern[1:], "%")+"%")
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, scanSummary)
}

// Get returns a community. Private communities are invisible (404) to non-members.
func (s *Service) Get(ctx context.Context, p auth.Principal, id uuid.UUID) (Community, error) {
	rows, err := s.pool.Query(ctx, `SELECT `+summaryCols+` FROM communities c
		LEFT JOIN community_members me ON me.community_id = c.id AND me.account_id = $1 WHERE c.id = $2`, p.AccountID, id)
	if err != nil {
		return Community{}, err
	}
	cs, err := pgx.CollectRows(rows, scanSummary)
	if err != nil {
		return Community{}, err
	}
	if len(cs) == 0 {
		return Community{}, errNF
	}
	c := cs[0]
	m, err := s.member(ctx, s.pool, id, p.AccountID, false)
	if err != nil {
		return c, err
	}
	if m.State == "banned" || (c.Visibility == "private" && m.State != "active" && m.State != "requested") {
		return Community{}, errNF
	}
	crow, err := s.pool.Query(ctx, `SELECT conversation_id, name, kind FROM community_channels WHERE community_id = $1 ORDER BY position, name`, id)
	if err != nil {
		return c, err
	}
	c.Channels, err = pgx.CollectRows(crow, pgx.RowToStructByPos[Channel])
	if err != nil {
		return c, err
	}
	if m.State == "active" && rank(m.Role) >= 1 {
		_ = s.pool.QueryRow(ctx, `SELECT (SELECT count(*) FROM community_reports WHERE community_id = $1 AND state = 'open')::int,
			(SELECT count(*) FROM community_members WHERE community_id = $1 AND state = 'requested')::int`, id).Scan(&c.OpenReports, &c.Requests)
	}
	return c, nil
}

// Join joins an open community, asks to join one that needs approval, or joins with an invite.
func (s *Service) Join(ctx context.Context, p auth.Principal, id uuid.UUID, inviteCode string) (Community, error) {
	var visibility, mode string
	if err := s.pool.QueryRow(ctx, `SELECT visibility, join_mode FROM communities WHERE id = $1`, id).Scan(&visibility, &mode); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return Community{}, errNF
		}
		return Community{}, err
	}
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		m, err := s.member(ctx, tx, id, p.AccountID, true)
		if err != nil {
			return err
		}
		switch {
		case m.State == "banned":
			return errNF
		case m.State == "active" || m.State == "requested":
			return nil // idempotent
		}
		invited := false
		if inviteCode != "" {
			var cid uuid.UUID
			err := tx.QueryRow(ctx, `SELECT community_id FROM community_invites WHERE code = $1 AND revoked_at IS NULL AND expires_at > now()`, inviteCode).Scan(&cid)
			if err == nil && cid == id {
				invited = true
			} else if !errors.Is(err, pgx.ErrNoRows) && err != nil {
				return err
			}
			if !invited {
				return apperr.Invalid("invalid_invite", "This invite link is invalid or has expired")
			}
		}
		state := "active"
		switch {
		case invited:
		case visibility == "private":
			return errNF // not discoverable without an invite
		case mode == "request":
			state = "requested"
		case mode == "invite":
			return apperr.Forbidden("invite_only", "This community is invite-only")
		}
		if _, err := tx.Exec(ctx, `INSERT INTO community_members (community_id, account_id, role, state) VALUES ($1, $2, 'member', $3)
			ON CONFLICT (community_id, account_id) DO UPDATE SET role = 'member', state = EXCLUDED.state, joined_at = now()`, id, p.AccountID, state); err != nil {
			return err
		}
		if state == "active" {
			chs, err := s.channelIDs(ctx, tx, id)
			if err != nil {
				return err
			}
			if err := s.channels.SetChannelMember(ctx, tx, chs, p.AccountID, "member", true); err != nil {
				return err
			}
		}
		return audit(ctx, tx, id, p.AccountID, "join:"+state, nil)
	})
	if err != nil {
		return Community{}, err
	}
	s.changed(ctx, id)
	return s.Get(ctx, p, id)
}

// Leave leaves a community (the owner must hand over ownership first).
func (s *Service) Leave(ctx context.Context, p auth.Principal, id uuid.UUID) error {
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		m, err := s.member(ctx, tx, id, p.AccountID, true)
		if err != nil {
			return err
		}
		if m.State != "active" && m.State != "requested" {
			return errNF
		}
		if m.Role == "owner" {
			return apperr.Invalid("owner_cannot_leave", "Make someone else the owner before leaving")
		}
		if _, err := tx.Exec(ctx, `UPDATE community_members SET state = 'left', role = 'member' WHERE community_id = $1 AND account_id = $2`, id, p.AccountID); err != nil {
			return err
		}
		chs, err := s.channelIDs(ctx, tx, id)
		if err != nil {
			return err
		}
		return s.channels.SetChannelMember(ctx, tx, chs, p.AccountID, "", false)
	})
	if err == nil {
		s.changed(ctx, id, p.AccountID)
	}
	return err
}

// requireRole loads my active membership and checks I hold at least minRole.
func (s *Service) requireRole(ctx context.Context, q db.Querier, id, acc uuid.UUID, minRole string) (membership, error) {
	m, err := s.member(ctx, q, id, acc, false)
	if err != nil {
		return m, err
	}
	if m.State != "active" {
		return m, errNF
	}
	if rank(m.Role) < rank(minRole) {
		return m, apperr.Forbidden("forbidden", "You don't have permission to do that")
	}
	return m, nil
}

// Member is a community member as seen by other members.
type Member struct {
	User identity.PublicUser `json:"user"`
	Role string              `json:"role"`
	// State is "active", or "requested" (visible to moderators only).
	State string `json:"state"`
}

// Members lists members (and, for moderators, pending requests).
func (s *Service) Members(ctx context.Context, p auth.Principal, id uuid.UUID) ([]Member, error) {
	me, err := s.requireRole(ctx, s.pool, id, p.AccountID, "member")
	if err != nil {
		return nil, err
	}
	states := []string{"active"}
	if rank(me.Role) >= 1 {
		states = append(states, "requested")
	}
	rows, err := s.pool.Query(ctx, `SELECT account_id, role, state FROM community_members WHERE community_id = $1 AND state = ANY($2)
		ORDER BY CASE role WHEN 'owner' THEN 0 WHEN 'admin' THEN 1 WHEN 'moderator' THEN 2 ELSE 3 END, joined_at LIMIT 1000`, id, states)
	if err != nil {
		return nil, err
	}
	type row struct {
		ID          uuid.UUID
		Role, State string
	}
	rs, err := pgx.CollectRows(rows, pgx.RowToStructByPos[row])
	if err != nil {
		return nil, err
	}
	ids := make([]uuid.UUID, len(rs))
	for i, r := range rs {
		ids[i] = r.ID
	}
	users, err := s.users.UsersByID(ctx, ids)
	if err != nil {
		return nil, err
	}
	out := []Member{}
	for _, r := range rs {
		if u, ok := users[r.ID]; ok {
			out = append(out, Member{User: u, Role: r.Role, State: r.State})
		}
	}
	return out, nil
}

// Moderate applies a moderation action to a member: approve, reject, remove, ban, unban, or
// role:<admin|moderator|member|owner>. Rules: you can only act on people ranked below you;
// moderators approve/reject/remove members; admins also ban and appoint moderators; only the
// owner appoints admins or transfers ownership.
func (s *Service) Moderate(ctx context.Context, p auth.Principal, id, target uuid.UUID, action string) error {
	if target == p.AccountID {
		return apperr.Invalid("invalid_target", "You can't do that to yourself")
	}
	var notify bool
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		me, err := s.requireRole(ctx, tx, id, p.AccountID, "moderator")
		if err != nil {
			return err
		}
		t, err := s.member(ctx, tx, id, target, true)
		if err != nil {
			return err
		}
		if t.State == "" && action != "ban" {
			return apperr.NotFound("Member not found")
		}
		if t.State != "" && rank(t.Role) >= rank(me.Role) {
			return apperr.Forbidden("forbidden", "You can only manage people with a lower role than yours")
		}
		chs, err := s.channelIDs(ctx, tx, id)
		if err != nil {
			return err
		}
		setState := func(state string) error {
			_, err := tx.Exec(ctx, `INSERT INTO community_members (community_id, account_id, role, state) VALUES ($1, $2, 'member', $3)
				ON CONFLICT (community_id, account_id) DO UPDATE SET state = EXCLUDED.state, role = 'member'`, id, target, state)
			return err
		}
		switch {
		case action == "approve" || action == "reject":
			if t.State != "requested" {
				return apperr.Invalid("not_requested", "There is no request to answer")
			}
			if action == "reject" {
				if err := setState("left"); err != nil {
					return err
				}
				break
			}
			if err := setState("active"); err != nil {
				return err
			}
			if err := s.channels.SetChannelMember(ctx, tx, chs, target, "member", true); err != nil {
				return err
			}
		case action == "remove" || action == "ban":
			if action == "ban" && rank(me.Role) < 2 {
				return apperr.Forbidden("forbidden", "Only admins can ban")
			}
			if err := setState(map[string]string{"remove": "removed", "ban": "banned"}[action]); err != nil {
				return err
			}
			if err := s.channels.SetChannelMember(ctx, tx, chs, target, "", false); err != nil {
				return err
			}
		case action == "unban":
			if rank(me.Role) < 2 || t.State != "banned" {
				return apperr.Invalid("not_banned", "This person isn't banned")
			}
			if err := setState("left"); err != nil {
				return err
			}
		case strings.HasPrefix(action, "role:"):
			role := strings.TrimPrefix(action, "role:")
			if t.State != "active" || rank(role) == 0 && role != "member" {
				return apperr.Invalid("invalid_role", "Invalid role change")
			}
			if role == "owner" {
				if me.Role != "owner" {
					return apperr.Forbidden("forbidden", "Only the owner can transfer ownership")
				}
				if _, err := tx.Exec(ctx, `UPDATE community_members SET role = 'admin' WHERE community_id = $1 AND account_id = $2`, id, p.AccountID); err != nil {
					return err
				}
				if err := s.channels.SetChannelMember(ctx, tx, chs, p.AccountID, "admin", true); err != nil {
					return err
				}
			} else if rank(role) >= rank(me.Role) {
				return apperr.Forbidden("forbidden", "You can only give roles below your own")
			}
			if _, err := tx.Exec(ctx, `UPDATE community_members SET role = $3 WHERE community_id = $1 AND account_id = $2`, id, target, role); err != nil {
				return err
			}
			if err := s.channels.SetChannelMember(ctx, tx, chs, target, role, true); err != nil {
				return err
			}
		default:
			return apperr.Invalid("invalid_action", "Unknown action")
		}
		notify = true
		return audit(ctx, tx, id, p.AccountID, action, &target)
	})
	if err == nil && notify {
		s.changed(ctx, id, target)
	}
	return err
}

// Update changes name, description, join mode or image (admins+).
type Update struct {
	Name        *string    `json:"name"`
	Description *string    `json:"description"`
	JoinMode    *string    `json:"join_mode"`
	AvatarID    *uuid.UUID `json:"avatar_attachment_id"`
}

// UpdateCommunity applies an Update.
func (s *Service) UpdateCommunity(ctx context.Context, p auth.Principal, id uuid.UUID, u Update) (Community, error) {
	if _, err := s.requireRole(ctx, s.pool, id, p.AccountID, "admin"); err != nil {
		return Community{}, err
	}
	if u.Name != nil {
		n := strings.TrimSpace(*u.Name)
		if n == "" || utf8.RuneCountInString(n) > 60 {
			return Community{}, apperr.Invalid("invalid_name", "Names are 1–60 characters")
		}
		u.Name = &n
	}
	if u.Description != nil && utf8.RuneCountInString(*u.Description) > 500 {
		return Community{}, apperr.Invalid("invalid_description", "Descriptions are at most 500 characters")
	}
	if u.JoinMode != nil && *u.JoinMode != "open" && *u.JoinMode != "request" && *u.JoinMode != "invite" {
		return Community{}, apperr.Invalid("invalid_join_mode", "Invalid join mode")
	}
	if u.AvatarID != nil {
		var ok bool
		if err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM attachments WHERE id = $1 AND purpose = 'community' AND uploader_account_id = $2
			AND kind = 'image' AND deleted_at IS NULL)`, *u.AvatarID, p.AccountID).Scan(&ok); err != nil || !ok {
			return Community{}, apperr.Invalid("invalid_attachment", "Upload the image first")
		}
	}
	_, err := s.pool.Exec(ctx, `UPDATE communities SET name = COALESCE($2, name), description = COALESCE($3, description),
		join_mode = COALESCE($4, join_mode), avatar_attachment_id = COALESCE($5, avatar_attachment_id) WHERE id = $1`,
		id, u.Name, u.Description, u.JoinMode, u.AvatarID)
	var pe *pgconn.PgError
	if errors.As(err, &pe) && pe.Code == "23514" {
		return Community{}, apperr.Invalid("invalid_join_mode", "Private communities can't be open")
	}
	if err != nil {
		return Community{}, err
	}
	s.changed(ctx, id)
	return s.Get(ctx, p, id)
}

// CreateChannel adds a channel (admins+).
func (s *Service) CreateChannel(ctx context.Context, p auth.Principal, id uuid.UUID, name, kind string) (Community, error) {
	name = strings.ToLower(strings.TrimPrefix(strings.TrimSpace(name), "#"))
	if !channelRe.MatchString(name) {
		return Community{}, apperr.Invalid("invalid_channel", "Channel names are 1–32 lowercase letters, digits or -")
	}
	policy := map[string]string{"text": "everyone", "announcement": "admins"}[kind]
	if policy == "" {
		return Community{}, apperr.Invalid("invalid_kind", "kind must be text or announcement")
	}
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := s.requireRole(ctx, tx, id, p.AccountID, "admin"); err != nil {
			return err
		}
		var n int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM community_channels WHERE community_id = $1`, id).Scan(&n); err != nil {
			return err
		}
		if n >= 50 {
			return apperr.Invalid("too_many_channels", "Communities can have up to 50 channels")
		}
		rows, err := tx.Query(ctx, `SELECT account_id, role FROM community_members WHERE community_id = $1 AND state = 'active'`, id)
		if err != nil {
			return err
		}
		type row struct {
			ID   uuid.UUID
			Role string
		}
		rs, err := pgx.CollectRows(rows, pgx.RowToStructByPos[row])
		if err != nil {
			return err
		}
		members := map[uuid.UUID]string{}
		for _, r := range rs {
			members[r.ID] = r.Role
		}
		conv, err := s.channels.CreateChannel(ctx, tx, "#"+name, policy, p.AccountID, members)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO community_channels (conversation_id, community_id, name, kind, position) VALUES ($1, $2, $3, $4, $5)`,
			conv, id, name, kind, n); err != nil {
			return err
		}
		return audit(ctx, tx, id, p.AccountID, "channel:create", &conv)
	})
	var pe *pgconn.PgError
	if errors.As(err, &pe) && pe.Code == "23505" {
		return Community{}, apperr.Conflict("channel_exists", "A channel with that name already exists")
	}
	if err != nil {
		return Community{}, err
	}
	s.changed(ctx, id)
	return s.Get(ctx, p, id)
}

// EnsureBoard gives an older community its "What's happening" board (any active member may
// trigger it; it is created once).
func (s *Service) EnsureBoard(ctx context.Context, p auth.Principal, id uuid.UUID) (Community, error) {
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := s.requireRole(ctx, tx, id, p.AccountID, "member"); err != nil {
			return err
		}
		// Serialise concurrent first opens.
		if _, err := tx.Exec(ctx, `SELECT 1 FROM communities WHERE id = $1 FOR UPDATE`, id); err != nil {
			return err
		}
		var exists bool
		if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM community_channels WHERE community_id = $1 AND kind = 'board')`, id).Scan(&exists); err != nil || exists {
			return err
		}
		rows, err := tx.Query(ctx, `SELECT account_id, role FROM community_members WHERE community_id = $1 AND state = 'active'`, id)
		if err != nil {
			return err
		}
		type row struct {
			ID   uuid.UUID
			Role string
		}
		rs, err := pgx.CollectRows(rows, pgx.RowToStructByPos[row])
		if err != nil {
			return err
		}
		members := map[uuid.UUID]string{}
		for _, r := range rs {
			members[r.ID] = r.Role
		}
		conv, err := s.channels.CreateChannel(ctx, tx, "#whats-happening", "everyone", p.AccountID, members)
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `INSERT INTO community_channels (conversation_id, community_id, name, kind, position) VALUES ($1, $2, 'whats-happening', 'board', -1)`, conv, id)
		return err
	})
	if err != nil {
		return Community{}, err
	}
	s.changed(ctx, id)
	return s.Get(ctx, p, id)
}

// Invite is a shareable invite code.
type Invite struct {
	Code      string    `json:"code"`
	ExpiresAt time.Time `json:"expires_at"`
}

// CreateInvite makes a 7-day invite code (admins+).
func (s *Service) CreateInvite(ctx context.Context, p auth.Principal, id uuid.UUID) (Invite, error) {
	if _, err := s.requireRole(ctx, s.pool, id, p.AccountID, "admin"); err != nil {
		return Invite{}, err
	}
	b := make([]byte, 12)
	_, _ = rand.Read(b)
	inv := Invite{Code: base64.RawURLEncoding.EncodeToString(b), ExpiresAt: time.Now().Add(7 * 24 * time.Hour)}
	_, err := s.pool.Exec(ctx, `INSERT INTO community_invites (code, community_id, created_by, expires_at) VALUES ($1, $2, $3, $4)`,
		inv.Code, id, p.AccountID, inv.ExpiresAt)
	return inv, err
}

// ByInvite resolves an invite code to the community (so private ones can be previewed and joined).
func (s *Service) ByInvite(ctx context.Context, p auth.Principal, code string) (Community, error) {
	var id uuid.UUID
	err := s.pool.QueryRow(ctx, `SELECT community_id FROM community_invites WHERE code = $1 AND revoked_at IS NULL AND expires_at > now()`, code).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return Community{}, apperr.NotFound("This invite link is invalid or has expired")
	}
	if err != nil {
		return Community{}, err
	}
	rows, err := s.pool.Query(ctx, `SELECT `+summaryCols+` FROM communities c
		LEFT JOIN community_members me ON me.community_id = c.id AND me.account_id = $1 WHERE c.id = $2`, p.AccountID, id)
	if err != nil {
		return Community{}, err
	}
	cs, err := pgx.CollectRows(rows, scanSummary)
	if err != nil || len(cs) == 0 {
		return Community{}, errNF
	}
	return cs[0], nil
}

// ReportInput reports a channel message or a member to the community's moderators.
type ReportInput struct {
	TargetKind     string     `json:"target_kind"` // message | member
	AccountID      *uuid.UUID `json:"account_id"`
	ConversationID *uuid.UUID `json:"conversation_id"`
	Seq            *int64     `json:"seq"`
	Reason         string     `json:"reason"`
}

// Report files a report (any active member).
func (s *Service) Report(ctx context.Context, p auth.Principal, id uuid.UUID, in ReportInput) error {
	if _, err := s.requireRole(ctx, s.pool, id, p.AccountID, "member"); err != nil {
		return err
	}
	in.Reason = strings.TrimSpace(in.Reason)
	if in.Reason == "" || utf8.RuneCountInString(in.Reason) > 500 {
		return apperr.Invalid("invalid_reason", "Say briefly what's wrong (up to 500 characters)")
	}
	switch in.TargetKind {
	case "message":
		if in.ConversationID == nil || in.Seq == nil {
			return apperr.Invalid("invalid_target", "conversation_id and seq are required")
		}
		var ok bool
		if err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM community_channels WHERE conversation_id = $1 AND community_id = $2)`,
			*in.ConversationID, id).Scan(&ok); err != nil || !ok {
			return apperr.Invalid("invalid_target", "That message isn't in this community")
		}
		_ = s.pool.QueryRow(ctx, `SELECT sender_account_id FROM messages WHERE conversation_id = $1 AND seq = $2`, *in.ConversationID, *in.Seq).Scan(&in.AccountID)
	case "member":
		if in.AccountID == nil {
			return apperr.Invalid("invalid_target", "account_id is required")
		}
	default:
		return apperr.Invalid("invalid_target", "target_kind must be message or member")
	}
	var open int
	if err := s.pool.QueryRow(ctx, `SELECT count(*) FROM community_reports WHERE reporter_id = $1 AND created_at > now() - interval '1 day'`, p.AccountID).Scan(&open); err != nil {
		return err
	}
	if open >= 50 {
		return apperr.RateLimited()
	}
	_, err := s.pool.Exec(ctx, `INSERT INTO community_reports (id, community_id, reporter_id, target_kind, target_account_id, conversation_id, seq, reason)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`, uuid.Must(uuid.NewV7()), id, p.AccountID, in.TargetKind, in.AccountID, in.ConversationID, in.Seq, in.Reason)
	if err == nil {
		mods, _ := s.moderators(ctx, id)
		s.notify.Notify(mods, map[string]any{"type": "community.updated", "community_id": id})
	}
	return err
}

func (s *Service) moderators(ctx context.Context, id uuid.UUID) ([]uuid.UUID, error) {
	rows, err := s.pool.Query(ctx, `SELECT account_id FROM community_members WHERE community_id = $1 AND state = 'active' AND role <> 'member'`, id)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

// ReportItem is a report in the moderation queue. The reported message text is not copied into
// the report; moderators open the channel to see it (it may already be deleted).
type ReportItem struct {
	ID             uuid.UUID            `json:"id"`
	TargetKind     string               `json:"target_kind"`
	Target         *identity.PublicUser `json:"target,omitempty"`
	ConversationID *uuid.UUID           `json:"conversation_id,omitempty"`
	Seq            *int64               `json:"seq,omitempty"`
	Reason         string               `json:"reason"`
	CreatedAt      time.Time            `json:"created_at"`
}

// Reports lists open reports (moderators+).
func (s *Service) Reports(ctx context.Context, p auth.Principal, id uuid.UUID) ([]ReportItem, error) {
	if _, err := s.requireRole(ctx, s.pool, id, p.AccountID, "moderator"); err != nil {
		return nil, err
	}
	rows, err := s.pool.Query(ctx, `SELECT id, target_kind, target_account_id, conversation_id, seq, reason, created_at FROM community_reports
		WHERE community_id = $1 AND state = 'open' ORDER BY created_at LIMIT 200`, id)
	if err != nil {
		return nil, err
	}
	type row struct {
		ID        uuid.UUID
		Kind      string
		Target    *uuid.UUID
		Conv      *uuid.UUID
		Seq       *int64
		Reason    string
		CreatedAt time.Time
	}
	rs, err := pgx.CollectRows(rows, pgx.RowToStructByPos[row])
	if err != nil {
		return nil, err
	}
	var ids []uuid.UUID
	for _, r := range rs {
		if r.Target != nil {
			ids = append(ids, *r.Target)
		}
	}
	users, err := s.users.UsersByID(ctx, ids)
	if err != nil {
		return nil, err
	}
	out := []ReportItem{}
	for _, r := range rs {
		it := ReportItem{ID: r.ID, TargetKind: r.Kind, ConversationID: r.Conv, Seq: r.Seq, Reason: r.Reason, CreatedAt: r.CreatedAt}
		if r.Target != nil {
			if u, ok := users[*r.Target]; ok {
				it.Target = &u
			}
		}
		out = append(out, it)
	}
	return out, nil
}

// ResolveReport closes a report as actioned or dismissed (moderators+).
func (s *Service) ResolveReport(ctx context.Context, p auth.Principal, id, reportID uuid.UUID, outcome string) error {
	if outcome != "actioned" && outcome != "dismissed" {
		return apperr.Invalid("invalid_outcome", "outcome must be actioned or dismissed")
	}
	return db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := s.requireRole(ctx, tx, id, p.AccountID, "moderator"); err != nil {
			return err
		}
		tag, err := tx.Exec(ctx, `UPDATE community_reports SET state = $3, resolved_by = $4, resolved_at = now()
			WHERE id = $1 AND community_id = $2 AND state = 'open'`, reportID, id, outcome, p.AccountID)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return apperr.NotFound("Report not found")
		}
		return audit(ctx, tx, id, p.AccountID, "report:"+outcome, &reportID)
	})
}

// CanViewCommunityImage implements the attachment access rule for community images: public
// communities' images are visible to anyone signed in; private ones to members.
func (s *Service) CanViewCommunityImage(ctx context.Context, viewer, attachmentID uuid.UUID) (bool, error) {
	var ok bool
	err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM communities c
		LEFT JOIN community_members me ON me.community_id = c.id AND me.account_id = $1
		WHERE c.avatar_attachment_id = $2 AND (c.visibility = 'public' OR me.state = 'active'))`, viewer, attachmentID).Scan(&ok)
	return ok, err
}
