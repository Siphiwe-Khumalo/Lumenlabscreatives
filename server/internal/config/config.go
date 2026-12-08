// Package config loads and validates pingod configuration from environment
// variables. Every variable is documented in /.env.example.
package config

import (
	"encoding/base64"
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"
)

// Config is the validated runtime configuration.
type Config struct {
	Env             string
	HTTPAddr        string
	DatabaseURL     string
	AutoMigrate     bool
	LogLevel        string
	PasswordPepper  []byte
	PepperVersion   int
	Argon2MemoryKiB uint32
	Argon2Time      uint32
	AccessTokenTTL  time.Duration
	RefreshTokenTTL time.Duration
	AllowedOrigins  []string // CORS + WebSocket origin allow-list ("*" only allowed in local)
	MaxMessageBytes int
	TrustProxy      bool   // honour X-Forwarded-For for client IPs (only behind a trusted LB)
	RateLimits      bool   // per-IP/per-device rate limiting (must be true outside local/test)
	MediaDir        string // filesystem blob store for attachments (never PostgreSQL)
	MaxUploadBytes  int    // per-document upload limit (photos/videos have their own limits)
	FFmpeg          string // "auto" (find on PATH), "off", or a path: optional video posters/renditions
	MailProvider    string // memory (local/test) | resend | none (temporary: no email at all)
	// EmailVerification: "required" (sign-up needs an emailed code) or "deferred" (temporary
	// launch mode: accounts are activated immediately; emails stay marked unverified).
	EmailVerification string
	ResendAPIKey      string // secret: environment only, never logged
	MailFrom          string // e.g. "Pingo <onboarding@resend.dev>"
	GiphyAPIKey       string // secret, optional: enables GIF search (GIPHY); empty = local GIFs only
	AnthropicAPIKey   string // secret, optional: enables Pip, the AI assistant (Claude API)
	AIModel           string // Claude model id for Pip
	AIDailyLimit      int    // Pip messages per account per day
	AIModelOverride   any    // tests only: a fake ai.Completer
	STUNURLs          string // comma-separated stun: URLs handed to call clients
	TURNURLs          string // comma-separated turn:/turns: URLs (coturn)
	TURNSecret        string // secret: coturn static-auth-secret for short-lived TURN credentials
	FCMCredentials    string // secret: Firebase service-account JSON (raw or base64) for push; empty = push off
	PushLog           bool   // local dev: log pushes instead of sending
	AdminToken        string // secret: release/flag management API (>= 32 chars); empty disables it
	WebDir            string // optional: Flutter web build served at "/" (same origin as the API)
	DownloadsDir      string // optional: folder with pingo-X.Y.Z+B.apk files, served at /download
	APKURL            string // optional: external APK link for /download (e.g. a GitHub release asset)
	PublicURL         string // https://… public address (Render sets RENDER_EXTERNAL_URL); used for update links
	APKSHA256         string // its SHA-256 (shown on the page)
	BlobStore         string // fs (default; PINGO_MEDIA_DIR) | s3 (Supabase Storage / R2 / S3)
	S3Endpoint        string
	S3Region          string
	S3Bucket          string
	S3AccessKey       string        // secret
	S3SecretKey       string        // secret
	MediaGrace        time.Duration // chat media erased this long after every member downloaded it (0 = keep)
	MediaMaxAge       time.Duration // ...or at this age regardless
}

// Load reads configuration using getenv (os.Getenv in production; a map in tests).
func Load(getenv func(string) string) (Config, error) {
	var errs []error
	get := func(k, def string) string {
		if v := strings.TrimSpace(getenv(k)); v != "" {
			return v
		}
		return def
	}
	dur := func(k, def string) time.Duration {
		d, err := time.ParseDuration(get(k, def))
		if err != nil || d <= 0 {
			errs = append(errs, fmt.Errorf("%s: invalid duration", k))
		}
		return d
	}
	num := func(k string, def int) int {
		n, err := strconv.Atoi(get(k, strconv.Itoa(def)))
		if err != nil || n <= 0 {
			errs = append(errs, fmt.Errorf("%s: must be a positive integer", k))
		}
		return n
	}

	c := Config{
		Env:             get("PINGO_ENV", "local"),
		HTTPAddr:        get("PINGO_HTTP_ADDR", ""),
		DatabaseURL:     get("PINGO_DATABASE_URL", ""),
		AutoMigrate:     get("PINGO_AUTO_MIGRATE", "false") == "true",
		LogLevel:        get("PINGO_LOG_LEVEL", "info"),
		PepperVersion:   num("PINGO_PASSWORD_PEPPER_VERSION", 1),
		Argon2MemoryKiB: uint32(num("PINGO_ARGON2_MEMORY_KIB", 64*1024)),
		Argon2Time:      uint32(num("PINGO_ARGON2_ITERATIONS", 3)),
		AccessTokenTTL:  dur("PINGO_ACCESS_TOKEN_TTL", "15m"),
		RefreshTokenTTL: dur("PINGO_REFRESH_TOKEN_TTL", "2160h"),
		MaxMessageBytes: num("PINGO_MAX_MESSAGE_BYTES", 64*1024),
		TrustProxy:      get("PINGO_TRUST_PROXY", "false") == "true",
		RateLimits:      get("PINGO_RATE_LIMIT_ENABLED", "true") == "true",
		MediaDir:        get("PINGO_MEDIA_DIR", ""),
		MaxUploadBytes:  num("PINGO_MAX_UPLOAD_BYTES", 25*1024*1024),
		FFmpeg:          get("PINGO_FFMPEG", "auto"),
		MailProvider:    get("PINGO_MAIL_PROVIDER", ""),
		ResendAPIKey:    get("PINGO_RESEND_API_KEY", ""),
		MailFrom:        get("PINGO_MAIL_FROM", ""),
		GiphyAPIKey:     get("PINGO_GIPHY_API_KEY", ""),
		AnthropicAPIKey: get("ANTHROPIC_API_KEY", ""),
		AIModel:         get("PINGO_AI_MODEL", "claude-opus-5-5"),
		AIDailyLimit:    num("PINGO_AI_DAILY_LIMIT", 50),
		STUNURLs:        get("PINGO_STUN_URLS", ""),
		TURNURLs:        get("PINGO_TURN_URLS", ""),
		TURNSecret:      get("PINGO_TURN_SECRET", ""),
		AdminToken:      get("PINGO_ADMIN_TOKEN", ""),
		FCMCredentials:  get("PINGO_FCM_CREDENTIALS", ""),
		PushLog:         get("PINGO_PUSH_LOG", "false") == "true",
		WebDir:          get("PINGO_WEB_DIR", ""),
		DownloadsDir:    get("PINGO_DOWNLOADS_DIR", ""),
		APKURL:          get("PINGO_ANDROID_APK_URL", ""),
		PublicURL:       get("PINGO_PUBLIC_URL", get("RENDER_EXTERNAL_URL", "")),
		APKSHA256:       get("PINGO_ANDROID_APK_SHA256", ""),
		BlobStore:       get("PINGO_BLOB_STORE", "fs"),
		MediaGrace:      durOrZero(get("PINGO_MEDIA_RETENTION_GRACE", "")),
		MediaMaxAge:     durOrZero(get("PINGO_MEDIA_RETENTION_MAX", "720h")),
		S3Endpoint:      get("PINGO_S3_ENDPOINT", ""),
		S3Region:        get("PINGO_S3_REGION", ""),
		S3Bucket:        get("PINGO_S3_BUCKET", ""),
		S3AccessKey:     get("PINGO_S3_ACCESS_KEY", ""),
		S3SecretKey:     get("PINGO_S3_SECRET_KEY", ""),
	}
	if c.MediaGrace == 0 && getenv("PINGO_MEDIA_RETENTION_GRACE") == "" && c.Env != "local" && c.Env != "test" {
		c.MediaGrace = 48 * time.Hour // production default: phones keep media, the server doesn't
	}
	if c.HTTPAddr == "" { // Render and similar hosts provide PORT
		if p := get("PORT", ""); p != "" {
			c.HTTPAddr = ":" + p
		} else {
			c.HTTPAddr = ":8080"
		}
	}
	switch c.BlobStore {
	case "fs":
	case "s3":
		if c.S3Endpoint == "" || c.S3Bucket == "" || c.S3AccessKey == "" || c.S3SecretKey == "" {
			errs = append(errs, errors.New("PINGO_BLOB_STORE=s3 needs PINGO_S3_ENDPOINT, PINGO_S3_BUCKET, PINGO_S3_ACCESS_KEY and PINGO_S3_SECRET_KEY"))
		}
		if c.MediaDir == "" {
			c.MediaDir = "/tmp/pingo-staging" // only used for temporary upload staging
		}
	default:
		errs = append(errs, errors.New("PINGO_BLOB_STORE: must be fs or s3"))
	}
	if c.MediaDir == "" {
		if c.Env == "local" || c.Env == "test" {
			c.MediaDir = ".devdata/media"
		} else {
			errs = append(errs, errors.New("PINGO_MEDIA_DIR: required outside local/test"))
		}
	}
	c.EmailVerification = get("PINGO_EMAIL_VERIFICATION", "")
	if c.EmailVerification == "" {
		if c.MailProvider == "" && c.Env != "local" && c.Env != "test" {
			c.EmailVerification = "deferred"
		} else {
			c.EmailVerification = "required"
		}
	}
	if c.EmailVerification != "required" && c.EmailVerification != "deferred" {
		errs = append(errs, errors.New("PINGO_EMAIL_VERIFICATION: must be required or deferred"))
	}
	if c.MailProvider == "" {
		switch {
		case c.Env == "local" || c.Env == "test":
			c.MailProvider = "memory"
		case c.EmailVerification == "deferred":
			c.MailProvider = "none"
		default:
			errs = append(errs, errors.New("PINGO_MAIL_PROVIDER: required when PINGO_EMAIL_VERIFICATION=required (resend)"))
		}
	}
	if c.MailProvider == "memory" && c.Env != "local" && c.Env != "test" {
		errs = append(errs, errors.New("PINGO_MAIL_PROVIDER=memory is only for local/test: verification emails would never be delivered"))
	}
	if c.MailProvider == "none" && c.EmailVerification == "required" {
		errs = append(errs, errors.New("PINGO_MAIL_PROVIDER=none needs PINGO_EMAIL_VERIFICATION=deferred"))
	}
	switch c.Env {
	case "local", "test", "dev", "staging", "production":
	default:
		errs = append(errs, errors.New("PINGO_ENV: must be local|test|dev|staging|production"))
	}
	if c.DatabaseURL == "" {
		errs = append(errs, errors.New("PINGO_DATABASE_URL: required"))
	}
	pepper, err := base64.StdEncoding.DecodeString(get("PINGO_PASSWORD_PEPPER", ""))
	if err != nil || len(pepper) < 32 {
		errs = append(errs, errors.New("PINGO_PASSWORD_PEPPER: required, base64 of at least 32 random bytes"))
	}
	c.PasswordPepper = pepper
	if !c.RateLimits && c.Env != "local" && c.Env != "test" {
		errs = append(errs, errors.New("PINGO_RATE_LIMIT_ENABLED: cannot be disabled outside local/test"))
	}
	if c.Argon2MemoryKiB < 19*1024 && (c.Env == "staging" || c.Env == "production") {
		errs = append(errs, errors.New("PINGO_ARGON2_MEMORY_KIB: must be >= 19456 outside local/test"))
	}
	for _, o := range strings.Split(get("PINGO_ALLOWED_ORIGINS", ""), ",") {
		if o = strings.TrimSpace(o); o != "" {
			if o == "*" && c.Env != "local" && c.Env != "test" {
				errs = append(errs, errors.New("PINGO_ALLOWED_ORIGINS: '*' is only permitted in local/test"))
			}
			c.AllowedOrigins = append(c.AllowedOrigins, o)
		}
	}
	if c.AdminToken != "" && len(c.AdminToken) < 32 {
		errs = append(errs, errors.New("PINGO_ADMIN_TOKEN: must be at least 32 characters"))
	}
	return c, errors.Join(errs...)
}

func durOrZero(s string) time.Duration {
	if s == "" || s == "0" || s == "off" {
		return 0
	}
	d, err := time.ParseDuration(s)
	if err != nil || d < 0 {
		return 0
	}
	return d
}
