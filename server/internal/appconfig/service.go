// Package appconfig serves app update information and remote feature flags. Flags only switch
// client features on/off; every feature is still authorised server-side by its own module.
package appconfig

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
	"pingo/server/internal/auth"
	"pingo/server/internal/httpx"
)

type Service struct {
	// Broadcast pushes "Pingo ✓: <title>" to everyone except those who muted it (set by the app).
	Broadcast  func(title, body string, except func() map[string]bool)
	pool       *pgxpool.Pool
	adminToken string // PINGO_ADMIN_TOKEN; empty disables admin endpoints
	mu         sync.Mutex
	cache      []Flag
	cachedAt   time.Time
}

func NewService(pool *pgxpool.Pool, adminToken string) *Service {
	return &Service{pool: pool, adminToken: adminToken}
}

type Release struct {
	ID           uuid.UUID `json:"id"`
	Platform     string    `json:"platform"`
	Version      string    `json:"version"`
	Build        int       `json:"build"`
	MinSupported int       `json:"min_supported"`
	Mandatory    bool      `json:"mandatory"`
	Notes        string    `json:"notes"`
	URL          string    `json:"url"`
	SHA256       *string   `json:"sha256,omitempty"`
	SizeBytes    *int64    `json:"size_bytes,omitempty"`
	Published    bool      `json:"published"`
	CreatedAt    time.Time `json:"created_at"`
}

type Flag struct {
	Key            string   `json:"key"`
	Enabled        bool     `json:"enabled"`
	Platforms      []string `json:"platforms"`
	RolloutPercent int      `json:"rollout_percent"`
	MinBuild       int      `json:"min_build"`
	Description    string   `json:"description"`
}

const relCols = `id, platform, version, build, min_supported, mandatory, notes, url, sha256, size_bytes, published, created_at`

func scanRel(r pgx.CollectableRow) (Release, error) {
	var x Release
	err := r.Scan(&x.ID, &x.Platform, &x.Version, &x.Build, &x.MinSupported, &x.Mandatory, &x.Notes, &x.URL, &x.SHA256, &x.SizeBytes, &x.Published, &x.CreatedAt)
	return x, err
}

// UpdateInfo tells a client whether it should update.
type UpdateInfo struct {
	Platform        string    `json:"platform"`
	CurrentBuild    int       `json:"current_build"`
	Latest          *Release  `json:"latest,omitempty"`
	UpdateAvailable bool      `json:"update_available"`
	Mandatory       bool      `json:"mandatory"` // below the minimum supported build, or a mandatory release was skipped
	History         []Release `json:"history"`   // releases newer than the client (release notes)
}

func validPlatform(p string) bool { return p == "android" || p == "ios" }

func (s *Service) Check(ctx context.Context, platform string, build int) (UpdateInfo, error) {
	info := UpdateInfo{Platform: platform, CurrentBuild: build, History: []Release{}}
	if !validPlatform(platform) {
		return info, nil // web always runs the latest deployed version
	}
	rows, err := s.pool.Query(ctx, `SELECT `+relCols+` FROM app_releases WHERE platform = $1 AND published AND build > $2 ORDER BY build DESC LIMIT 20`, platform, build)
	if err != nil {
		return info, err
	}
	if info.History, err = pgx.CollectRows(rows, scanRel); err != nil {
		return info, err
	}
	if len(info.History) == 0 {
		return info, nil
	}
	latest := info.History[0]
	info.Latest, info.UpdateAvailable = &latest, true
	info.Mandatory = build < latest.MinSupported
	for _, r := range info.History {
		info.Mandatory = info.Mandatory || r.Mandatory
	}
	return info, nil
}

func bucket(account uuid.UUID, key string) int {
	h := sha256.Sum256(append(account[:], key...))
	return int(binary.BigEndian.Uint32(h[:4]) % 100)
}

func (s *Service) flags(ctx context.Context) ([]Flag, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.cache != nil && time.Since(s.cachedAt) < 15*time.Second {
		return s.cache, nil
	}
	rows, err := s.pool.Query(ctx, `SELECT key, enabled, platforms, rollout_percent, min_build, description FROM feature_flags ORDER BY key`)
	if err != nil {
		return nil, err
	}
	fs, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Flag, error) {
		var f Flag
		return f, r.Scan(&f.Key, &f.Enabled, &f.Platforms, &f.RolloutPercent, &f.MinBuild, &f.Description)
	})
	if err == nil {
		s.cache, s.cachedAt = fs, time.Now()
	}
	return fs, err
}

func (s *Service) invalidate() {
	s.mu.Lock()
	s.cache = nil
	s.mu.Unlock()
}

// Evaluate resolves flags for one user/platform/build (stable percentage buckets per account).
func (s *Service) Evaluate(ctx context.Context, account uuid.UUID, platform string, build int) (map[string]bool, error) {
	fs, err := s.flags(ctx)
	if err != nil {
		return nil, err
	}
	out := map[string]bool{}
	for _, f := range fs {
		on := f.Enabled && build >= f.MinBuild && bucket(account, f.Key) < f.RolloutPercent
		if on && platform != "" {
			found := false
			for _, p := range f.Platforms {
				found = found || p == platform
			}
			on = found
		}
		out[f.Key] = on
	}
	return out, nil
}

// Enabled is for server-side kill switches (a disabled feature is refused even by old clients).
func (s *Service) Enabled(ctx context.Context, account uuid.UUID, key string) bool {
	m, err := s.Evaluate(ctx, account, "", 1<<30)
	if err != nil {
		return true // fail open on config read errors: authorisation is still enforced
	}
	v, ok := m[key]
	return !ok || v
}

// FeatureGuard returns an error when a feature is switched off.
func (s *Service) FeatureGuard(ctx context.Context, account uuid.UUID, key string) error {
	if s == nil || s.Enabled(ctx, account, key) {
		return nil
	}
	return &apperr.Error{Status: 503, Code: "feature_disabled", Detail: "This feature is temporarily unavailable"}
}

// ---- admin (release management) ----

// RequireAdmin checks the admin token (Authorization: Bearer PINGO_ADMIN_TOKEN) for other
// modules' operator endpoints; 404 when unset or wrong.
func (s *Service) RequireAdmin(r *http.Request) error { return s.admin(r) }

func (s *Service) admin(r *http.Request) error {
	tok := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
	if s.adminToken == "" || len(tok) < 32 || subtle.ConstantTimeCompare([]byte(tok), []byte(s.adminToken)) != 1 {
		return apperr.NotFound("Not found")
	}
	return nil
}

var semver = regexp.MustCompile(`^[0-9]+\.[0-9]+\.[0-9]+$`)

type ReleaseInput struct {
	Platform     string  `json:"platform"`
	Version      string  `json:"version"`
	Build        int     `json:"build"`
	MinSupported int     `json:"min_supported"`
	Mandatory    bool    `json:"mandatory"`
	Notes        string  `json:"notes"`
	URL          string  `json:"url"`
	SHA256       *string `json:"sha256"`
	SizeBytes    *int64  `json:"size_bytes"`
	Published    bool    `json:"published"`
}

func (s *Service) CreateRelease(ctx context.Context, in ReleaseInput) (Release, error) {
	if !validPlatform(in.Platform) || !semver.MatchString(in.Version) || in.Build <= 0 || len(in.Notes) > 8000 {
		return Release{}, apperr.Invalid("invalid_release", "platform, version (x.y.z) and build are required")
	}
	if in.MinSupported <= 0 {
		in.MinSupported = 1
	}
	if in.MinSupported > in.Build {
		return Release{}, apperr.Invalid("invalid_release", "min_supported can't exceed build")
	}
	if !strings.HasPrefix(in.URL, "https://") && !(in.Platform == "ios" && (strings.HasPrefix(in.URL, "itms-beta://") || strings.HasPrefix(in.URL, "itms-services://"))) {
		return Release{}, apperr.Invalid("invalid_url", "Release URLs must be HTTPS (or TestFlight/itms-services on iOS)")
	}
	if in.Platform == "android" && (in.SHA256 == nil || len(*in.SHA256) != 64 || !strings.HasPrefix(in.URL, "https://")) {
		return Release{}, apperr.Invalid("sha256_required", "Android releases need an HTTPS APK URL and its SHA-256")
	}
	if in.SHA256 != nil {
		v := strings.ToLower(*in.SHA256)
		in.SHA256 = &v
	}
	rows, err := s.pool.Query(ctx, `INSERT INTO app_releases (id, platform, version, build, min_supported, mandatory, notes, url, sha256, size_bytes, published)
		VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) RETURNING `+relCols,
		uuid.Must(uuid.NewV7()), in.Platform, in.Version, in.Build, in.MinSupported, in.Mandatory, in.Notes, in.URL, in.SHA256, in.SizeBytes, in.Published)
	if err != nil {
		return Release{}, err
	}
	rs, err := pgx.CollectRows(rows, scanRel)
	if err != nil {
		if strings.Contains(err.Error(), "duplicate key") {
			return Release{}, apperr.Conflict("build_exists", "That build number already exists")
		}
		return Release{}, err
	}
	return rs[0], nil
}

func (s *Service) Routes(mux *http.ServeMux, a auth.Authenticator) {
	j := func(fn func(r *http.Request) (int, any, error)) http.HandlerFunc {
		return func(w http.ResponseWriter, r *http.Request) {
			st, body, err := fn(r)
			if err != nil {
				httpx.Error(w, r, err)
				return
			}
			if body == nil {
				w.WriteHeader(st)
				return
			}
			w.Header().Set("Cache-Control", "no-store")
			httpx.JSON(w, st, body)
		}
	}
	// Public: update check (works signed out, e.g. on the welcome screen).
	mux.HandleFunc("GET /v1/app/update", j(func(r *http.Request) (int, any, error) {
		build, _ := strconv.Atoi(r.URL.Query().Get("build"))
		info, err := s.Check(r.Context(), r.URL.Query().Get("platform"), build)
		return 200, info, err
	}))
	s.announcementRoutes(mux, j, a)
	// Signed in: flags evaluated for this account.
	mux.HandleFunc("GET /v1/app/config", auth.Require(a, func(w http.ResponseWriter, r *http.Request, p auth.Principal) {
		build, _ := strconv.Atoi(r.URL.Query().Get("build"))
		plat := r.URL.Query().Get("platform")
		if plat != "android" && plat != "ios" && plat != "web" {
			plat = ""
		}
		fl, err := s.Evaluate(r.Context(), p.AccountID, plat, build)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		httpx.JSON(w, 200, map[string]any{"flags": fl, "ttl_s": 300})
	}))
	// Admin (release management): bearer PINGO_ADMIN_TOKEN; 404 when unset or wrong.
	mux.HandleFunc("GET /v1/admin/releases", j(func(r *http.Request) (int, any, error) {
		if err := s.admin(r); err != nil {
			return 0, nil, err
		}
		rows, err := s.pool.Query(r.Context(), `SELECT `+relCols+` FROM app_releases ORDER BY platform, build DESC`)
		if err != nil {
			return 0, nil, err
		}
		rs, err := pgx.CollectRows(rows, scanRel)
		return 200, map[string]any{"releases": rs}, err
	}))
	mux.HandleFunc("POST /v1/admin/releases", j(func(r *http.Request) (int, any, error) {
		if err := s.admin(r); err != nil {
			return 0, nil, err
		}
		var in ReleaseInput
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		rel, err := s.CreateRelease(r.Context(), in)
		return 201, rel, err
	}))
	mux.HandleFunc("PATCH /v1/admin/releases/{id}", j(func(r *http.Request) (int, any, error) {
		if err := s.admin(r); err != nil {
			return 0, nil, err
		}
		id, err := uuid.Parse(r.PathValue("id"))
		if err != nil {
			return 0, nil, apperr.NotFound("Not found")
		}
		var in struct {
			Published *bool `json:"published"`
			Mandatory *bool `json:"mandatory"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		tag, err := s.pool.Exec(r.Context(), `UPDATE app_releases SET published = COALESCE($2, published), mandatory = COALESCE($3, mandatory) WHERE id = $1`, id, in.Published, in.Mandatory)
		if err == nil && tag.RowsAffected() == 0 {
			err = apperr.NotFound("Not found")
		}
		return 204, nil, err
	}))
	mux.HandleFunc("GET /v1/admin/flags", j(func(r *http.Request) (int, any, error) {
		if err := s.admin(r); err != nil {
			return 0, nil, err
		}
		s.invalidate()
		fs, err := s.flags(r.Context())
		return 200, map[string]any{"flags": fs}, err
	}))
	mux.HandleFunc("PUT /v1/admin/flags/{key}", j(func(r *http.Request) (int, any, error) {
		if err := s.admin(r); err != nil {
			return 0, nil, err
		}
		var in struct {
			Enabled        *bool    `json:"enabled"`
			Platforms      []string `json:"platforms"`
			RolloutPercent *int     `json:"rollout_percent"`
			MinBuild       *int     `json:"min_build"`
			Description    *string  `json:"description"`
		}
		if err := httpx.Decode(nil, r, &in); err != nil {
			return 0, nil, err
		}
		for _, p := range in.Platforms {
			if p != "android" && p != "ios" && p != "web" {
				return 0, nil, apperr.Invalid("invalid_platform", "platforms: android, ios, web")
			}
		}
		if in.RolloutPercent != nil && (*in.RolloutPercent < 0 || *in.RolloutPercent > 100) {
			return 0, nil, apperr.Invalid("invalid_rollout", "rollout_percent 0–100")
		}
		_, err := s.pool.Exec(r.Context(), `INSERT INTO feature_flags (key, enabled, platforms, rollout_percent, min_build, description)
			VALUES ($1, COALESCE($2,false), COALESCE($3::text[],'{android,ios,web}'), COALESCE($4,100), COALESCE($5,0), COALESCE($6,''))
			ON CONFLICT (key) DO UPDATE SET enabled = COALESCE($2, feature_flags.enabled), platforms = COALESCE($3::text[], feature_flags.platforms),
			rollout_percent = COALESCE($4, feature_flags.rollout_percent), min_build = COALESCE($5, feature_flags.min_build),
			description = COALESCE($6, feature_flags.description), updated_at = now()`,
			r.PathValue("key"), in.Enabled, in.Platforms, in.RolloutPercent, in.MinBuild, in.Description)
		if err != nil {
			var e interface{ SQLState() string }
			if errors.As(err, &e) && e.SQLState() == "23514" {
				return 0, nil, apperr.Invalid("invalid_key", "Invalid flag key")
			}
			return 0, nil, err
		}
		s.invalidate()
		return 204, nil, nil
	}))
}

var apkFile = regexp.MustCompile(`^pingo-([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\.apk$`)

// AutoPublishAPKs registers every pingo-X.Y.Z+BUILD.apk in dir as a published Android release
// (download URL under baseURL/download/, SHA-256 computed here). Release notes are read from
// pingo-X.Y.Z+BUILD.txt next to the APK when present. Existing builds are left untouched, so
// releases created through the admin API keep their settings.
func (s *Service) AutoPublishAPKs(ctx context.Context, dir, baseURL string) (int, error) {
	if dir == "" || !strings.HasPrefix(baseURL, "https://") {
		return 0, nil
	}
	ents, err := os.ReadDir(dir)
	if err != nil {
		return 0, err
	}
	n := 0
	for _, e := range ents {
		m := apkFile.FindStringSubmatch(e.Name())
		if m == nil {
			continue
		}
		build, _ := strconv.Atoi(m[2])
		path := filepath.Join(dir, e.Name())
		f, err := os.Open(path)
		if err != nil {
			continue
		}
		h := sha256.New()
		size, err := io.Copy(h, f)
		f.Close()
		if err != nil {
			continue
		}
		notes := ""
		if b, err := os.ReadFile(strings.TrimSuffix(path, ".apk") + ".txt"); err == nil {
			notes = strings.TrimSpace(string(b))
		}
		sum := hex.EncodeToString(h.Sum(nil))
		tag, err := s.pool.Exec(ctx, `INSERT INTO app_releases (id, platform, version, build, min_supported, mandatory, notes, url, sha256, size_bytes, published)
			VALUES ($1, 'android', $2, $3, 1, false, $4, $5, $6, $7, true) ON CONFLICT (platform, build) DO NOTHING`,
			uuid.Must(uuid.NewV7()), m[1], build, notes, strings.TrimRight(baseURL, "/")+"/download/"+e.Name(), sum, size)
		if err != nil {
			return n, err
		}
		n += int(tag.RowsAffected())
	}
	return n, nil
}
