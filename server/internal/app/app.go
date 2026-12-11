// Package app wires modules into an http.Handler. Used by cmd/pingod and integration tests.
package app

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"pingo/server/internal/ai"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/appconfig"
	"pingo/server/internal/blobstore"
	"pingo/server/internal/calls"
	"pingo/server/internal/communities"
	"pingo/server/internal/config"
	"pingo/server/internal/conversations"
	"pingo/server/internal/httpx"
	"pingo/server/internal/identity"
	"pingo/server/internal/mail"
	"pingo/server/internal/presence"
	"pingo/server/internal/push"
	"pingo/server/internal/realtime"
	"pingo/server/internal/stories"
	"pingo/server/internal/studio"
	"pingo/server/internal/transcode"
)

// Version is set at build time via -ldflags.
var Version = "dev"

// App holds the wired modules.
type App struct {
	Handler  http.Handler
	Identity *identity.Service
	Convs    *conversations.Service
	Calls    *calls.Service
	Config   *appconfig.Service
	Push     *push.Service
	Stories  *stories.Service
	Mail     mail.Sender
	Hub      *realtime.Hub
	logger   *slog.Logger
}

// New builds the application.
func New(cfg config.Config, pool *pgxpool.Pool, logger *slog.Logger) (*App, error) {
	var blobs blobstore.Store
	var err error
	if cfg.BlobStore == "s3" {
		blobs, err = blobstore.NewS3(blobstore.S3Config{Endpoint: cfg.S3Endpoint, Region: cfg.S3Region, Bucket: cfg.S3Bucket,
			AccessKey: cfg.S3AccessKey, SecretKey: cfg.S3SecretKey})
	} else {
		blobs, err = blobstore.NewFS(cfg.MediaDir)
	}
	if err != nil {
		return nil, err
	}
	hub := realtime.NewHub(logger)
	ids := identity.NewService(pool, identity.PasswordHasher{
		Pepper: cfg.PasswordPepper, Memory: cfg.Argon2MemoryKiB, Time: cfg.Argon2Time, Threads: 1,
	}, cfg.PepperVersion, cfg.AccessTokenTTL, cfg.RefreshTokenTTL)
	mailer, err := mail.New(cfg.MailProvider, cfg.ResendAPIKey, cfg.MailFrom)
	if err != nil {
		return nil, err
	}
	if mailer != nil {
		ids.SetMailer(mailer)
	}
	ids.SetDeferredEmailVerification(cfg.EmailVerification == "deferred")
	// Push: wraps the realtime hub so devices without a live connection get a content-free
	// wake-up ("New message" / "Incoming call").
	var pushSender push.Sender
	if cfg.FCMCredentials != "" {
		f, err := push.NewFCM(cfg.FCMCredentials)
		if err != nil {
			return nil, err
		}
		pushSender = f
	} else if cfg.PushLog {
		pushSender = push.Log{L: logger}
	}
	pusher := push.NewService(pool, hub, pushSender, logger)
	pusher.CallLabel = func(call any) (string, string) { return callLabel(pool, call) }
	pusher.MessageLabel = func(m conversations.Message) (string, string) { return messageLabel(pool, m) }
	convs := conversations.NewService(pool, ids, pusher, blobs, cfg.MaxMessageBytes, cfg.MaxUploadBytes)
	pusher.Muted = func(id uuid.UUID) map[uuid.UUID]bool { return convs.MutedMembers(context.Background(), id) }
	convs.Blocks = ids
	hub.EnableTyping(convs)
	ff := transcode.New(cfg.FFmpeg)
	convs.EnableTranscoding(ff)
	if ff.Available() {
		logger.Info("ffmpeg found: video posters and low renditions enabled")
	}
	sts := stories.NewService(pool, convs, convs, ids, hub)
	convs.SetStatusAccess(sts)
	convs.SetRetention(conversations.Retention{Grace: cfg.MediaGrace, Max: cfg.MediaMaxAge})
	comms := communities.NewService(pool, convs, ids, hub)
	convs.SetCommunityAccess(comms)
	convs.SetProfileAccess(ids)
	var gifs studio.GIFProvider
	if cfg.GiphyAPIKey != "" {
		gifs = &studio.Giphy{Key: cfg.GiphyAPIKey}
	}
	std := studio.NewService(pool, convs, gifs)
	convs.SetStudioAccess(std)
	cfgSvc := appconfig.NewService(pool, cfg.AdminToken)
	cfgSvc.Broadcast = pusher.Broadcast
	// APKs shipped with the server become in-app updates automatically (no manual release step).
	if n, err := cfgSvc.AutoPublishAPKs(context.Background(), cfg.DownloadsDir, cfg.PublicURL); err != nil {
		logger.Warn("auto-publish APKs failed", "err", err)
	} else if n > 0 {
		logger.Info("published Android releases from the downloads folder", "count", n)
	}
	cls := calls.NewService(pool, convs, pusher, calls.ParseICE(cfg.STUNURLs, cfg.TURNURLs, cfg.TURNSecret))
	pres := presence.New(convs, ids, hub)
	hub.OnPresence(pres.Changed)

	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		httpx.JSON(w, http.StatusOK, map[string]string{"status": "ok", "version": Version})
	})
	mux.HandleFunc("GET /readyz", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
		defer cancel()
		if err := pool.Ping(ctx); err != nil {
			httpx.JSON(w, http.StatusServiceUnavailable, map[string]string{"status": "unavailable", "database": "down"})
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]string{"status": "ok", "database": "up"})
	})
	ids.Routes(mux, cfg.TrustProxy, cfg.RateLimits)
	convs.Routes(mux, ids, cfg.RateLimits)
	sts.Routes(mux, ids, cfg.RateLimits)
	sts.AdminRoutes(mux, cfgSvc.RequireAdmin, convs)
	pres.Routes(mux, ids)
	comms.Routes(mux, ids, cfg.RateLimits)
	std.Routes(mux, ids, cfg.RateLimits)
	cls.Routes(mux, ids, cfg.RateLimits)
	var model ai.Completer
	if cfg.AnthropicAPIKey != "" {
		model = ai.NewClaude(cfg.AnthropicAPIKey, cfg.AIModel)
	}
	if m, ok := cfg.AIModelOverride.(ai.Completer); ok {
		model = m
	}
	pip := ai.NewService(pool, model, cfg.AIDailyLimit, logger)
	pip.Flags = cfgSvc
	pip.Routes(mux, ids, cfg.RateLimits)
	cfgSvc.Routes(mux, ids)
	pusher.Routes(mux, ids)
	cls.Flags, std.Flags, comms.Flags = cfgSvc, cfgSvc, cfgSvc
	mux.HandleFunc("GET /v1/ws", hub.Handler(ids, cfg.AllowedOrigins))
	// Local development only: read the in-memory outbox so you can register without an email
	// provider. Never registered outside local/test or with a real provider.
	if mem, ok := mailer.(*mail.Memory); ok && (cfg.Env == "local" || cfg.Env == "test") {
		mux.HandleFunc("GET /v1/dev/mail", func(w http.ResponseWriter, r *http.Request) {
			m, found := mem.Latest(r.URL.Query().Get("to"))
			if !found {
				http.NotFound(w, r)
				return
			}
			httpx.JSON(w, http.StatusOK, map[string]string{"to": m.To, "subject": m.Subject, "text": m.Text})
		})
	}

	if cfg.WebDir != "" {
		mux.Handle("/", webApp(cfg.WebDir))
	}
	if cfg.DownloadsDir != "" || cfg.APKURL != "" {
		dl := downloads(cfg.DownloadsDir, cfg.APKURL, cfg.APKSHA256)
		mux.Handle("/download", dl)
		mux.Handle("/download/", dl)
	}
	mux.HandleFunc("GET /g/{code}", invitePage(cfg.DownloadsDir != "" || cfg.APKURL != ""))
	h := httpx.CORS(mux, cfg.AllowedOrigins)
	h = httpx.Middleware(h, logger)
	return &App{Handler: h, Identity: ids, Convs: convs, Calls: cls, Config: cfgSvc, Push: pusher, Stories: sts, Mail: mailer, Hub: hub, logger: logger}, nil
}

// RunMaintenance performs periodic housekeeping until ctx ends: expired statuses are purged
// within 5 minutes of expiry (FR-STO-02); abandoned uploads hourly.
func (a *App) RunMaintenance(ctx context.Context) {
	go a.Stories.RunDrops(ctx) // "Drop later" statuses appear on time
	t := time.NewTicker(5 * time.Minute)
	defer t.Stop()
	for i := 0; ; i++ {
		if n, err := a.Stories.PurgeExpired(ctx); err != nil {
			a.logger.Error("maintenance: purge statuses", "err", err)
		} else if n > 0 {
			a.logger.Info("maintenance: purged expired statuses", "count", n)
		}
		if i%12 == 0 {
			a.Calls.Sweep(ctx)
			if n, err := a.Identity.PurgeUnverified(ctx); err == nil && n > 0 {
				a.logger.Info("maintenance: removed unverified registrations", "count", n)
			}
			if _, err := a.Convs.PurgeViewOnce(ctx); err != nil {
				a.logger.Warn("maintenance: view-once purge failed", "err", err)
			}
			if _, err := a.Convs.PurgeDeliveredMedia(ctx); err != nil {
				a.logger.Warn("maintenance: media retention failed", "err", err)
			}
			if n, err := a.Convs.CleanupOrphans(ctx); err != nil {
				a.logger.Error("maintenance: cleanup attachments", "err", err)
			} else if n > 0 {
				a.logger.Info("maintenance: removed abandoned uploads", "count", n)
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}

// callLabel names an incoming call for the ringing screen: who is calling (or which group) and
// whether it's voice or video. Only ever sent sealed to the callee's phone.
func callLabel(pool *pgxpool.Pool, call any) (string, string) {
	b, err := json.Marshal(call)
	if err != nil {
		return "", ""
	}
	var c struct {
		CallerID       uuid.UUID `json:"caller_id"`
		ConversationID uuid.UUID `json:"conversation_id"`
		Group          bool      `json:"group"`
		Video          bool      `json:"video"`
	}
	if json.Unmarshal(b, &c) != nil {
		return "", ""
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	var caller, title string
	_ = pool.QueryRow(ctx, `SELECT display_name FROM accounts WHERE id = $1`, c.CallerID).Scan(&caller)
	kind := "Voice call"
	if c.Video {
		kind = "Video call"
	}
	if c.Group {
		_ = pool.QueryRow(ctx, `SELECT COALESCE(title, '') FROM conversations WHERE id = $1`, c.ConversationID).Scan(&title)
		if title == "" {
			title = "Group call"
		}
		if caller != "" {
			return title, caller + " · group " + strings.ToLower(kind)
		}
		return title, "Group " + strings.ToLower(kind)
	}
	if caller == "" {
		return "", ""
	}
	return caller, kind
}

// messageLabel names a new message for its notification: the sender (1:1) or the group with
// the sender. No message text. Only ever sent sealed to the recipient's phone.
func messageLabel(pool *pgxpool.Pool, m conversations.Message) (string, string) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	var sender, kind, title string
	err := pool.QueryRow(ctx, `SELECT a.display_name, c.kind, COALESCE(c.title, '') FROM accounts a, conversations c WHERE a.id = $1 AND c.id = $2`,
		m.SenderID, m.ConversationID).Scan(&sender, &kind, &title)
	if err != nil || sender == "" {
		return "", ""
	}
	if kind == "direct" {
		return sender, "New message"
	}
	if title == "" {
		title = "Group"
	}
	return title, sender + ": New message"
}
