// Package stories implements Status (Phase 4A): short-lived text, photo and video updates
// shared with a chosen audience, viewer lists, reactions, mute and deletion.
//
// Interim (ADR-027): status text is server-readable like plain-v0 messages, and the app labels
// it as not end-to-end encrypted. Replies and reactions are sent by the client as ordinary
// one-to-one messages that reference the status (PRD FR-STO-04).
package stories

import (
	"context"
	"errors"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/conversations"
	"pingo/server/internal/db"
	"pingo/server/internal/identity"
	"pingo/server/internal/official"
)

const (
	lifetime        = 24 * time.Hour
	maxBodyRunes    = 700
	maxVideoMs      = 60_000 // FR-STO-01
	maxLiveStatuses = 30     // per author at a time
	maxListMembers  = 1000
)

// Audiences (OD-21: "contacts" = accounts with an accepted one-to-one chat).
const (
	AudienceContacts = "contacts" // all my contacts
	AudienceOnly     = "only"     // only these contacts
	AudienceExcept   = "except"   // my contacts except these
	AudiencePublic   = "public"   // anyone who opens my profile; my contacts see it in their list
	AudienceClose    = "close"    // my Close friends list
)

// Connections is implemented by conversations.Service.
type Connections interface {
	Connections(ctx context.Context, accountID uuid.UUID) ([]uuid.UUID, error)
}

// Media is implemented by conversations.Service (attachment storage).
type Media interface {
	ClaimStatusAttachment(ctx context.Context, accountID, attachmentID, statusID uuid.UUID) (conversations.AttachmentInfo, error)
	StatusAttachmentInfo(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]conversations.AttachmentInfo, error)
	DeleteStatusAttachment(ctx context.Context, id uuid.UUID)
}

// Users is implemented by identity.Service.
type Users interface {
	UsersByID(ctx context.Context, ids []uuid.UUID) (map[uuid.UUID]identity.PublicUser, error)
}

// Notifier delivers real-time events.
type Notifier interface {
	Notify(accountIDs []uuid.UUID, event any)
}

// Service is the stories module.
type Service struct {
	pool   *pgxpool.Pool
	conns  Connections
	media  Media
	users  Users
	notify Notifier
	now    func() time.Time
}

// NewService constructs the service.
func NewService(pool *pgxpool.Pool, c Connections, m Media, u Users, n Notifier) *Service {
	return &Service{pool: pool, conns: c, media: m, users: u, notify: n, now: time.Now}
}

// Status is one status update as seen by a viewer.
type Status struct {
	ID         uuid.UUID                     `json:"id"`
	AuthorID   uuid.UUID                     `json:"author_id"`
	Kind       string                        `json:"kind"` // text | image | video
	Body       *string                       `json:"body,omitempty"`
	Background *int                          `json:"background,omitempty"`
	Attachment *conversations.AttachmentInfo `json:"attachment,omitempty"`
	CreatedAt  time.Time                     `json:"created_at"`
	ExpiresAt  time.Time                     `json:"expires_at"`
	Viewed     bool                          `json:"viewed"`
	// Author-only fields.
	Audience  string `json:"audience,omitempty"`
	ViewCount *int   `json:"view_count,omitempty"`
	// CloseFriends: shared with the author's Close friends list (shown to viewers as 💜).
	CloseFriends bool `json:"close_friends,omitempty"`
	// Scheduled (author only): a "Drop later" status that hasn't dropped yet (CreatedAt is when).
	Scheduled bool `json:"scheduled,omitempty"`
}

// Group is one author's live statuses, oldest first.
type Group struct {
	Author    identity.PublicUser `json:"author"`
	Muted     bool                `json:"muted"`
	AllViewed bool                `json:"all_viewed"`
	LatestAt  time.Time           `json:"latest_at"`
	Statuses  []Status            `json:"statuses"`
}

// visible is the SQL condition for "viewer $1 may see status s".
const visible = `s.deleted_at IS NULL AND s.expires_at > now() AND (s.author_id = $1 OR s.created_at <= now()) AND (s.author_id = $1 OR s.audience = 'public'
	OR EXISTS (SELECT 1 FROM status_audience sa WHERE sa.status_id = s.id AND sa.account_id = $1))`

const statusCols = `s.id, s.author_id, s.kind, s.body, s.background, s.attachment_id, s.created_at, s.expires_at,
	EXISTS (SELECT 1 FROM status_views v WHERE v.status_id = s.id AND v.viewer_id = $1), s.audience,
	(SELECT count(*) FROM status_views v WHERE v.status_id = s.id)::int`

func (s *Service) scan(ctx context.Context, viewer uuid.UUID, rows pgx.Rows) ([]Status, error) {
	var out []Status
	var attIDs []uuid.UUID
	attOf := map[int]uuid.UUID{}
	for rows.Next() {
		var st Status
		var att *uuid.UUID
		var bg *int16
		var audience string
		var views int
		if err := rows.Scan(&st.ID, &st.AuthorID, &st.Kind, &st.Body, &bg, &att, &st.CreatedAt, &st.ExpiresAt, &st.Viewed,
			&audience, &views); err != nil {
			rows.Close()
			return nil, err
		}
		if bg != nil {
			b := int(*bg)
			st.Background = &b
		}
		if st.AuthorID == viewer {
			st.Audience, st.ViewCount = audience, &views
		}
		st.CloseFriends = audience == AudienceClose
		st.Scheduled = st.AuthorID == viewer && st.CreatedAt.After(s.now())
		if att != nil {
			attIDs = append(attIDs, *att)
			attOf[len(out)] = *att
		}
		out = append(out, st)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	infos, err := s.media.StatusAttachmentInfo(ctx, attIDs)
	if err != nil {
		return nil, err
	}
	for i, id := range attOf {
		if a, ok := infos[id]; ok {
			out[i].Attachment = &a
		}
	}
	return out, nil
}

// PostInput is a new status.
type PostInput struct {
	ClientID     uuid.UUID  `json:"client_id"`
	Kind         string     `json:"kind"`
	Body         string     `json:"body"`
	Background   *int       `json:"background"`
	AttachmentID *uuid.UUID `json:"attachment_id"`
	Audience     string     `json:"audience"` // empty = my default (status settings)
	// PublishAt schedules the status ("Drop later"): hidden from everyone but me until then;
	// its 24 hours start at that moment. Between 1 minute and 7 days ahead.
	PublishAt *time.Time `json:"publish_at"`
}

// Post publishes a status. Re-posting with the same client_id returns the original.
func (s *Service) Post(ctx context.Context, p auth.Principal, in PostInput) (Status, error) {
	if in.ClientID == uuid.Nil {
		return Status{}, apperr.Invalid("invalid_client_id", "client_id is required")
	}
	if st, err := s.byClientID(ctx, p.AccountID, in.ClientID); err == nil {
		return st, nil
	} else if !errors.Is(err, pgx.ErrNoRows) {
		return Status{}, err
	}
	in.Body = strings.TrimSpace(in.Body)
	if utf8.RuneCountInString(in.Body) > maxBodyRunes {
		return Status{}, apperr.TooLarge("Status text is too long")
	}
	switch in.Kind {
	case "text":
		if in.Body == "" {
			return Status{}, apperr.Invalid("empty_status", "Write something first")
		}
		if in.AttachmentID != nil {
			return Status{}, apperr.Invalid("attachment_mismatch", "Text statuses have no attachment")
		}
	case "image", "video":
		if in.AttachmentID == nil {
			return Status{}, apperr.Invalid("attachment_required", "Add a photo or video")
		}
	default:
		return Status{}, apperr.Invalid("invalid_kind", "kind must be text, image or video")
	}
	if in.Background != nil && (*in.Background < 0 || *in.Background > 15) {
		return Status{}, apperr.Invalid("invalid_background", "background must be 0–15")
	}
	if in.Audience == "" {
		set, err := s.Settings(ctx, p)
		if err != nil {
			return Status{}, err
		}
		in.Audience = set.DefaultAudience
	}
	audience, err := s.resolveAudience(ctx, p.AccountID, in.Audience)
	if err != nil {
		return Status{}, err
	}
	var live int
	if err := s.pool.QueryRow(ctx, `SELECT count(*) FROM statuses WHERE author_id = $1 AND deleted_at IS NULL AND expires_at > now()`,
		p.AccountID).Scan(&live); err != nil {
		return Status{}, err
	}
	if live >= maxLiveStatuses {
		return Status{}, apperr.Invalid("too_many_statuses", "You already have the maximum number of status updates")
	}

	id := uuid.Must(uuid.NewV7())
	if in.AttachmentID != nil {
		a, err := s.media.ClaimStatusAttachment(ctx, p.AccountID, *in.AttachmentID, id)
		if err != nil {
			return Status{}, err
		}
		if a.Kind != in.Kind {
			s.media.DeleteStatusAttachment(ctx, a.ID) // claimed but unusable: don't leave it linked
			return Status{}, apperr.Invalid("attachment_mismatch", "Attachment type does not match the status type")
		}
		if a.Kind == "video" && (a.DurationMs == nil || *a.DurationMs > maxVideoMs) {
			s.media.DeleteStatusAttachment(ctx, a.ID)
			return Status{}, apperr.Invalid("video_too_long", "Status videos can be up to 60 seconds")
		}
	}
	var body *string
	if in.Body != "" {
		body = &in.Body
	}
	now := s.now()
	scheduled := false
	if in.PublishAt != nil {
		if in.PublishAt.Before(now.Add(time.Minute)) || in.PublishAt.After(now.Add(7*24*time.Hour)) {
			if in.AttachmentID != nil {
				s.media.DeleteStatusAttachment(ctx, *in.AttachmentID)
			}
			return Status{}, apperr.Invalid("invalid_publish_at", "Pick a time between 1 minute and 7 days from now")
		}
		now, scheduled = in.PublishAt.UTC(), true
	}
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `INSERT INTO statuses (id, author_id, client_id, kind, audience, body, background, attachment_id, created_at, expires_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
			id, p.AccountID, in.ClientID, in.Kind, in.Audience, body, in.Background, in.AttachmentID, now, now.Add(lifetime)); err != nil {
			return err
		}
		if len(audience) > 0 {
			_, err := tx.Exec(ctx, `INSERT INTO status_audience (status_id, account_id) SELECT $1, unnest($2::uuid[])`, id, audience)
			return err
		}
		return nil
	})
	if err != nil {
		if in.AttachmentID != nil {
			s.media.DeleteStatusAttachment(ctx, *in.AttachmentID)
		}
		var pe *pgconn.PgError
		if errors.As(err, &pe) && pe.Code == "23505" { // concurrent duplicate post
			return s.byClientID(ctx, p.AccountID, in.ClientID)
		}
		return Status{}, err
	}
	st, err := s.byClientID(ctx, p.AccountID, in.ClientID)
	if err != nil {
		return Status{}, err
	}
	notifyIDs := audience
	if in.Audience == AudiencePublic {
		notifyIDs, _ = s.conns.Connections(ctx, p.AccountID)
	}
	if scheduled { // nobody else can see it yet: only refresh my own devices
		notifyIDs = nil
	}
	s.notify.Notify(append(notifyIDs, p.AccountID), map[string]any{"type": "status.new", "author_id": p.AccountID, "status_id": id})
	return st, nil
}

func (s *Service) byClientID(ctx context.Context, author, clientID uuid.UUID) (Status, error) {
	rows, err := s.pool.Query(ctx, `SELECT `+statusCols+` FROM statuses s WHERE s.author_id = $1 AND s.client_id = $2 AND s.deleted_at IS NULL`, author, clientID)
	if err != nil {
		return Status{}, err
	}
	sts, err := s.scan(ctx, author, rows)
	if err != nil {
		return Status{}, err
	}
	if len(sts) == 0 {
		return Status{}, pgx.ErrNoRows
	}
	return sts[0], nil
}

// resolveAudience snapshots who may see a new status (nil for public).
func (s *Service) resolveAudience(ctx context.Context, author uuid.UUID, audience string) ([]uuid.UUID, error) {
	if audience == AudiencePublic {
		return nil, nil
	}
	contacts, err := s.conns.Connections(ctx, author)
	if err != nil {
		return nil, err
	}
	switch audience {
	case AudienceContacts:
		return contacts, nil
	case AudienceOnly, AudienceExcept, AudienceClose:
		list, err := s.listMembers(ctx, author, audience)
		if err != nil {
			return nil, err
		}
		in := map[uuid.UUID]bool{}
		for _, id := range list {
			in[id] = true
		}
		out := []uuid.UUID{}
		for _, c := range contacts {
			if in[c] == (audience != AudienceExcept) {
				out = append(out, c)
			}
		}
		return out, nil
	}
	return nil, apperr.Invalid("invalid_audience", "audience must be contacts, only, except, close or public")
}

func (s *Service) listMembers(ctx context.Context, owner uuid.UUID, list string) ([]uuid.UUID, error) {
	rows, err := s.pool.Query(ctx, `SELECT member_id FROM status_list_members WHERE account_id = $1 AND list = $2`, owner, list)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

// Feed returns my statuses and my contacts' statuses that I may see, grouped by author:
// me first, then authors with unseen updates (newest first), then fully seen, then muted.
// There is no discovery: public statuses of non-contacts appear only on their profile (the
// official Pingo account is the one exception).
func (s *Service) Feed(ctx context.Context, p auth.Principal) ([]Group, error) {
	contacts, err := s.conns.Connections(ctx, p.AccountID)
	if err != nil {
		return nil, err
	}
	// Everyone also sees the official Pingo account's statuses (always public).
	rows, err := s.pool.Query(ctx, `SELECT `+statusCols+` FROM statuses s WHERE `+visible+`
		AND (s.author_id = $1 OR s.author_id = ANY($2) OR s.author_id = $3) ORDER BY s.created_at`, p.AccountID, contacts, official.AccountID)
	if err != nil {
		return nil, err
	}
	sts, err := s.scan(ctx, p.AccountID, rows)
	if err != nil {
		return nil, err
	}
	muted := map[uuid.UUID]bool{}
	mrows, err := s.pool.Query(ctx, `SELECT muted_id FROM status_mutes WHERE account_id = $1`, p.AccountID)
	if err != nil {
		return nil, err
	}
	mids, err := pgx.CollectRows(mrows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return nil, err
	}
	for _, id := range mids {
		muted[id] = true
	}
	return s.group(ctx, p.AccountID, sts, muted)
}

func (s *Service) group(ctx context.Context, me uuid.UUID, sts []Status, muted map[uuid.UUID]bool) ([]Group, error) {
	by := map[uuid.UUID]*Group{}
	var order []uuid.UUID
	for _, st := range sts {
		g, ok := by[st.AuthorID]
		if !ok {
			g = &Group{Muted: muted[st.AuthorID], AllViewed: true}
			by[st.AuthorID] = g
			order = append(order, st.AuthorID)
		}
		g.Statuses = append(g.Statuses, st)
		if st.CreatedAt.After(g.LatestAt) {
			g.LatestAt = st.CreatedAt
		}
		if !st.Viewed && st.AuthorID != me {
			g.AllViewed = false
		}
	}
	users, err := s.users.UsersByID(ctx, order)
	if err != nil {
		return nil, err
	}
	out := []Group{}
	for _, id := range order {
		u, ok := users[id]
		if !ok {
			continue // author deleted their account
		}
		by[id].Author = u
		out = append(out, *by[id])
	}
	rank := func(g Group) int {
		switch {
		case g.Author.ID == me:
			return 0
		case g.Muted:
			return 3
		case !g.AllViewed:
			return 1
		}
		return 2
	}
	slices.SortStableFunc(out, func(a, b Group) int {
		if ra, rb := rank(a), rank(b); ra != rb {
			return ra - rb
		}
		return b.LatestAt.Compare(a.LatestAt)
	})
	return out, nil
}

// ByAuthor returns one author's statuses visible to me (used from a profile; includes public
// statuses of people who are not my contacts).
func (s *Service) ByAuthor(ctx context.Context, p auth.Principal, author uuid.UUID) (Group, error) {
	rows, err := s.pool.Query(ctx, `SELECT `+statusCols+` FROM statuses s WHERE `+visible+` AND s.author_id = $2 ORDER BY s.created_at`,
		p.AccountID, author)
	if err != nil {
		return Group{}, err
	}
	sts, err := s.scan(ctx, p.AccountID, rows)
	if err != nil {
		return Group{}, err
	}
	gs, err := s.group(ctx, p.AccountID, sts, map[uuid.UUID]bool{})
	if err != nil || len(gs) == 0 {
		users, uerr := s.users.UsersByID(ctx, []uuid.UUID{author})
		if uerr != nil || len(users) == 0 {
			return Group{}, apperr.NotFound("User not found")
		}
		return Group{Author: users[author], AllViewed: true, Statuses: []Status{}}, err
	}
	return gs[0], nil
}

var errStatusNotFound = apperr.NotFound("This status is no longer available")

// MarkViewed records that I viewed a status (optionally with a reaction). Viewing my own
// status is not recorded. Repeating it is harmless; a new reaction replaces the old one.
func (s *Service) MarkViewed(ctx context.Context, p auth.Principal, id uuid.UUID, reaction *string) error {
	if reaction != nil {
		r := strings.TrimSpace(*reaction)
		if r == "" || !conversations.ValidEmoji(r) {
			return apperr.Invalid("invalid_reaction", "Reactions must be a single emoji")
		}
		reaction = &r
	}
	var author uuid.UUID
	err := s.pool.QueryRow(ctx, `SELECT s.author_id FROM statuses s WHERE s.id = $2 AND `+visible, p.AccountID, id).Scan(&author)
	if errors.Is(err, pgx.ErrNoRows) {
		return errStatusNotFound
	}
	if err != nil {
		return err
	}
	if author == p.AccountID {
		return nil
	}
	tag, err := s.pool.Exec(ctx, `INSERT INTO status_views (status_id, viewer_id, reaction) VALUES ($1, $2, $3)
		ON CONFLICT (status_id, viewer_id) DO UPDATE SET reaction = COALESCE(EXCLUDED.reaction, status_views.reaction)
		WHERE EXCLUDED.reaction IS NOT NULL AND EXCLUDED.reaction IS DISTINCT FROM status_views.reaction`, id, p.AccountID, reaction)
	if err != nil {
		return err
	}
	if tag.RowsAffected() > 0 {
		s.notify.Notify([]uuid.UUID{author}, map[string]any{"type": "status.viewed", "status_id": id, "viewer_id": p.AccountID})
	}
	return nil
}

// Viewer is one entry of a status's viewer list.
type Viewer struct {
	User     identity.PublicUser `json:"user"`
	ViewedAt time.Time           `json:"viewed_at"`
	Reaction *string             `json:"reaction,omitempty"`
}

// Viewers lists who viewed my status (author only; there is no public view count).
func (s *Service) Viewers(ctx context.Context, p auth.Principal, id uuid.UUID) ([]Viewer, error) {
	var author uuid.UUID
	err := s.pool.QueryRow(ctx, `SELECT author_id FROM statuses s WHERE s.id = $2 AND `+visible, p.AccountID, id).Scan(&author)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && author != p.AccountID) {
		return nil, errStatusNotFound
	}
	if err != nil {
		return nil, err
	}
	rows, err := s.pool.Query(ctx, `SELECT viewer_id, viewed_at, reaction FROM status_views WHERE status_id = $1 ORDER BY viewed_at DESC`, id)
	if err != nil {
		return nil, err
	}
	type row struct {
		ID       uuid.UUID
		ViewedAt time.Time
		Reaction *string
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
	out := []Viewer{}
	for _, r := range rs {
		if u, ok := users[r.ID]; ok {
			out = append(out, Viewer{User: u, ViewedAt: r.ViewedAt, Reaction: r.Reaction})
		}
	}
	return out, nil
}

// Delete removes my status for everyone, including its media and viewer list.
func (s *Service) Delete(ctx context.Context, p auth.Principal, id uuid.UUID) error {
	var att *uuid.UUID
	var audience string
	var notify []uuid.UUID
	err := db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		err := tx.QueryRow(ctx, `SELECT attachment_id, audience FROM statuses WHERE id = $1 AND author_id = $2 AND deleted_at IS NULL FOR UPDATE`,
			id, p.AccountID).Scan(&att, &audience)
		if errors.Is(err, pgx.ErrNoRows) {
			return errStatusNotFound
		}
		if err != nil {
			return err
		}
		rows, err := tx.Query(ctx, `SELECT account_id FROM status_audience WHERE status_id = $1`, id)
		if err != nil {
			return err
		}
		if notify, err = pgx.CollectRows(rows, pgx.RowTo[uuid.UUID]); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `DELETE FROM statuses WHERE id = $1`, id)
		return err
	})
	if err != nil {
		return err
	}
	if att != nil {
		s.media.DeleteStatusAttachment(ctx, *att)
	}
	if audience == AudiencePublic {
		notify, _ = s.conns.Connections(ctx, p.AccountID)
	}
	s.notify.Notify(append(notify, p.AccountID), map[string]any{"type": "status.deleted", "author_id": p.AccountID, "status_id": id})
	return nil
}

// PurgeExpired hard-deletes expired statuses with their media, views and audience (FR-STO-02).
func (s *Service) PurgeExpired(ctx context.Context) (int, error) {
	rows, err := s.pool.Query(ctx, `DELETE FROM statuses WHERE id IN (SELECT id FROM statuses WHERE expires_at <= now() LIMIT 1000)
		RETURNING attachment_id`)
	if err != nil {
		return 0, err
	}
	atts, err := pgx.CollectRows(rows, pgx.RowTo[*uuid.UUID])
	if err != nil {
		return 0, err
	}
	for _, a := range atts {
		if a != nil {
			s.media.DeleteStatusAttachment(ctx, *a)
		}
	}
	return len(atts), nil
}

// CanViewStatusAttachment implements conversations.StatusAccess.
func (s *Service) CanViewStatusAttachment(ctx context.Context, viewer, attachmentID uuid.UUID) (bool, error) {
	var ok bool
	err := s.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM statuses s WHERE s.attachment_id = $2 AND `+visible+`)`, viewer, attachmentID).Scan(&ok)
	return ok, err
}

// Settings are my status privacy settings.
type Settings struct {
	DefaultAudience string                `json:"default_audience"`
	Only            []identity.PublicUser `json:"only"`
	Except          []identity.PublicUser `json:"except"`
	Close           []identity.PublicUser `json:"close"`
}

// Settings returns my status privacy settings.
func (s *Service) Settings(ctx context.Context, p auth.Principal) (Settings, error) {
	set := Settings{DefaultAudience: AudienceContacts, Only: []identity.PublicUser{}, Except: []identity.PublicUser{}, Close: []identity.PublicUser{}}
	err := s.pool.QueryRow(ctx, `SELECT default_audience FROM status_settings WHERE account_id = $1`, p.AccountID).Scan(&set.DefaultAudience)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return set, err
	}
	for _, l := range []string{AudienceOnly, AudienceExcept, AudienceClose} {
		ids, err := s.listMembers(ctx, p.AccountID, l)
		if err != nil {
			return set, err
		}
		users, err := s.users.UsersByID(ctx, ids)
		if err != nil {
			return set, err
		}
		list := []identity.PublicUser{}
		for _, id := range ids {
			if u, ok := users[id]; ok {
				list = append(list, u)
			}
		}
		slices.SortFunc(list, func(a, b identity.PublicUser) int { return strings.Compare(a.DisplayName, b.DisplayName) })
		switch l {
		case AudienceOnly:
			set.Only = list
		case AudienceExcept:
			set.Except = list
		default:
			set.Close = list
		}
	}
	return set, nil
}

// SettingsUpdate replaces my settings; nil fields are left unchanged.
type SettingsUpdate struct {
	DefaultAudience *string      `json:"default_audience"`
	Only            *[]uuid.UUID `json:"only"`
	Except          *[]uuid.UUID `json:"except"`
	Close           *[]uuid.UUID `json:"close"`
}

// UpdateSettings validates that list members are my contacts and saves.
func (s *Service) UpdateSettings(ctx context.Context, p auth.Principal, u SettingsUpdate) (Settings, error) {
	if u.DefaultAudience != nil {
		switch *u.DefaultAudience {
		case AudienceContacts, AudienceOnly, AudienceExcept, AudienceClose, AudiencePublic:
		default:
			return Settings{}, apperr.Invalid("invalid_audience", "audience must be contacts, only, except, close or public")
		}
	}
	contacts, err := s.conns.Connections(ctx, p.AccountID)
	if err != nil {
		return Settings{}, err
	}
	isContact := map[uuid.UUID]bool{}
	for _, c := range contacts {
		isContact[c] = true
	}
	for _, l := range []*[]uuid.UUID{u.Only, u.Except, u.Close} {
		if l == nil {
			continue
		}
		if len(*l) > maxListMembers {
			return Settings{}, apperr.Invalid("list_too_long", "Too many people in the list")
		}
		for _, id := range *l {
			if !isContact[id] {
				return Settings{}, apperr.Invalid("not_a_contact", "Lists can only contain your contacts")
			}
		}
	}
	err = db.InTx(ctx, s.pool, func(tx pgx.Tx) error {
		if u.DefaultAudience != nil {
			if _, err := tx.Exec(ctx, `INSERT INTO status_settings (account_id, default_audience) VALUES ($1, $2)
				ON CONFLICT (account_id) DO UPDATE SET default_audience = EXCLUDED.default_audience, updated_at = now()`,
				p.AccountID, *u.DefaultAudience); err != nil {
				return err
			}
		}
		for list, ids := range map[string]*[]uuid.UUID{AudienceOnly: u.Only, AudienceExcept: u.Except, AudienceClose: u.Close} {
			if ids == nil {
				continue
			}
			if _, err := tx.Exec(ctx, `DELETE FROM status_list_members WHERE account_id = $1 AND list = $2`, p.AccountID, list); err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `INSERT INTO status_list_members (account_id, list, member_id) SELECT $1, $2, unnest($3::uuid[])
				ON CONFLICT DO NOTHING`, p.AccountID, list, *ids); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		return Settings{}, err
	}
	return s.Settings(ctx, p)
}

// SetMuted hides (or unhides) someone's status updates from my list. Not visible to them.
func (s *Service) SetMuted(ctx context.Context, p auth.Principal, other uuid.UUID, muted bool) error {
	if other == p.AccountID {
		return apperr.Invalid("invalid_account", "You can't mute yourself")
	}
	if !muted {
		_, err := s.pool.Exec(ctx, `DELETE FROM status_mutes WHERE account_id = $1 AND muted_id = $2`, p.AccountID, other)
		return err
	}
	_, err := s.pool.Exec(ctx, `INSERT INTO status_mutes (account_id, muted_id) SELECT $1, id FROM accounts WHERE id = $2
		ON CONFLICT DO NOTHING`, p.AccountID, other)
	return err
}
