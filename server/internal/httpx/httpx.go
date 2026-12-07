// Package httpx contains shared HTTP plumbing: JSON encoding, RFC 9457 errors,
// middleware (request IDs, recovery, access logs, CORS) and rate limiting.
package httpx

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net"
	"net/http"
	"slices"
	"strings"
	"sync"
	"time"

	"pingo/server/internal/apperr"
)

const maxBodyBytes = 1 << 20

// Problem is an RFC 9457 problem document.
type Problem struct {
	Type      string            `json:"type"`
	Title     string            `json:"title"`
	Status    int               `json:"status"`
	Code      string            `json:"code"`
	Detail    string            `json:"detail,omitempty"`
	Retryable string            `json:"retryable,omitempty"`
	Errors    map[string]string `json:"errors,omitempty"`
	RequestID string            `json:"request_id,omitempty"`
}

// JSON writes v with the given status.
func JSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if v != nil {
		_ = json.NewEncoder(w).Encode(v)
	}
}

// Error writes err as a problem document. Unknown errors become 500 and are logged.
func Error(w http.ResponseWriter, r *http.Request, err error) {
	ae, ok := apperr.As(err)
	if !ok {
		slog.ErrorContext(r.Context(), "internal error", "err", err, "request_id", RequestID(r.Context()))
		ae = &apperr.Error{Status: http.StatusInternalServerError, Code: "internal", Detail: "Internal error", Retryable: "yes"}
	}
	w.Header().Set("Content-Type", "application/problem+json")
	w.WriteHeader(ae.Status)
	_ = json.NewEncoder(w).Encode(Problem{
		Type: "https://docs.pingo.app/errors/" + ae.Code, Title: http.StatusText(ae.Status), Status: ae.Status,
		Code: ae.Code, Detail: ae.Detail, Retryable: ae.Retryable, Errors: ae.Fields, RequestID: RequestID(r.Context()),
	})
}

// Decode strictly decodes a JSON body (size-limited, unknown fields rejected).
func Decode(w http.ResponseWriter, r *http.Request, v any) error {
	r.Body = http.MaxBytesReader(w, r.Body, maxBodyBytes)
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		var mbe *http.MaxBytesError
		if errors.As(err, &mbe) {
			return apperr.TooLarge("Request body too large")
		}
		return apperr.BadRequest("Malformed JSON body")
	}
	if _, err := dec.Token(); err != io.EOF {
		return apperr.BadRequest("Body must contain a single JSON object")
	}
	return nil
}

type ctxKey int

const requestIDKey ctxKey = 1

// RequestID returns the request ID stored in ctx.
func RequestID(ctx context.Context) string {
	s, _ := ctx.Value(requestIDKey).(string)
	return s
}

type statusRecorder struct {
	http.ResponseWriter
	status int
}

func (s *statusRecorder) WriteHeader(c int)           { s.status = c; s.ResponseWriter.WriteHeader(c) }
func (s *statusRecorder) Unwrap() http.ResponseWriter { return s.ResponseWriter }

// Middleware wraps the router with request IDs, panic recovery and access logs.
// Access logs record method, route pattern, status and latency only — never
// query strings, headers or bodies (they can carry tokens or content).
func Middleware(next http.Handler, logger *slog.Logger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b := make([]byte, 8)
		_, _ = rand.Read(b)
		id := hex.EncodeToString(b)
		r = r.WithContext(context.WithValue(r.Context(), requestIDKey, id))
		w.Header().Set("X-Request-Id", id)
		rec := &statusRecorder{ResponseWriter: w, status: 200}
		start := time.Now()
		defer func() {
			if p := recover(); p != nil {
				logger.Error("panic", "request_id", id, "panic", p)
				Error(rec, r, errors.New("panic"))
			}
			pattern := r.Pattern
			if pattern == "" {
				pattern = "unmatched"
			}
			logger.Info("http", "request_id", id, "route", pattern, "status", rec.status, "ms", time.Since(start).Milliseconds())
		}()
		next.ServeHTTP(rec, r)
	})
}

// CORS allows the configured origins (needed for the Flutter web build in development).
func CORS(next http.Handler, origins []string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		origin := r.Header.Get("Origin")
		if origin != "" && (slices.Contains(origins, "*") || slices.Contains(origins, origin)) {
			h := w.Header()
			h.Set("Access-Control-Allow-Origin", origin)
			h.Set("Vary", "Origin")
			h.Set("Access-Control-Allow-Headers", "Authorization, Content-Type, Idempotency-Key, X-Pingo-Filename, X-Pingo-Duration-Ms, Upload-Offset")
			h.Set("Access-Control-Allow-Methods", "GET, POST, PATCH, PUT, DELETE, OPTIONS")
			h.Set("Access-Control-Max-Age", "600")
			if r.Method == http.MethodOptions {
				w.WriteHeader(http.StatusNoContent)
				return
			}
		}
		next.ServeHTTP(w, r)
	})
}

// ClientIP returns the caller's IP (X-Forwarded-For only when trustProxy).
func ClientIP(r *http.Request, trustProxy bool) string {
	if trustProxy {
		if xff := r.Header.Get("X-Forwarded-For"); xff != "" {
			return strings.TrimSpace(strings.Split(xff, ",")[0])
		}
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

// RateLimiter is an in-memory token bucket per key. Single-instance only; a
// Redis-backed limiter replaces it when pingod runs on more than one node.
type RateLimiter struct {
	mu       sync.Mutex
	buckets  map[string]*bucket
	rate     float64 // tokens per second
	burst    float64
	now      func() time.Time
	Disabled bool
}

type bucket struct {
	tokens float64
	last   time.Time
}

// NewRateLimiter allows `burst` requests immediately and refills at perMinute/60 per second.
func NewRateLimiter(perMinute, burst int) *RateLimiter {
	return &RateLimiter{buckets: map[string]*bucket{}, rate: float64(perMinute) / 60, burst: float64(burst), now: time.Now}
}

// Allow consumes a token for key.
func (l *RateLimiter) Allow(key string) bool {
	if l.Disabled {
		return true
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	now := l.now()
	b, ok := l.buckets[key]
	if !ok {
		if len(l.buckets) > 100_000 { // crude memory bound
			l.buckets = map[string]*bucket{}
		}
		b = &bucket{tokens: l.burst, last: now}
		l.buckets[key] = b
	}
	b.tokens = min(l.burst, b.tokens+now.Sub(b.last).Seconds()*l.rate)
	b.last = now
	if b.tokens < 1 {
		return false
	}
	b.tokens--
	return true
}

// Limit wraps h with a rate limit keyed by keyFn.
func (l *RateLimiter) Limit(keyFn func(*http.Request) string, h http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !l.Allow(keyFn(r)) {
			w.Header().Set("Retry-After", "10")
			Error(w, r, apperr.RateLimited())
			return
		}
		h(w, r)
	}
}
