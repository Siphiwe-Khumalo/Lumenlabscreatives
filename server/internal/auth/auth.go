// Package auth carries the authenticated principal through request contexts and
// provides the bearer-token middleware. It has no storage of its own: token
// verification is delegated to an Authenticator (implemented by identity).
package auth

import (
	"context"
	"net/http"
	"strings"

	"github.com/google/uuid"

	"pingo/server/internal/apperr"
	"pingo/server/internal/httpx"
)

// Principal is the authenticated caller: an account acting through one device session.
type Principal struct {
	AccountID uuid.UUID
	DeviceID  uuid.UUID
	SessionID uuid.UUID
}

// Authenticator resolves an opaque access token.
type Authenticator interface {
	Authenticate(ctx context.Context, accessToken string) (Principal, error)
}

type ctxKey struct{}

// With stores p in ctx.
func With(ctx context.Context, p Principal) context.Context {
	return context.WithValue(ctx, ctxKey{}, p)
}

// From returns the principal; ok is false for unauthenticated requests.
func From(ctx context.Context) (Principal, bool) {
	p, ok := ctx.Value(ctxKey{}).(Principal)
	return p, ok
}

// BearerToken extracts the token from an Authorization header.
func BearerToken(r *http.Request) string {
	h := r.Header.Get("Authorization")
	if len(h) > 7 && strings.EqualFold(h[:7], "bearer ") {
		return strings.TrimSpace(h[7:])
	}
	return ""
}

// Require wraps h so it only runs for authenticated callers.
func Require(a Authenticator, h func(http.ResponseWriter, *http.Request, Principal)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		tok := BearerToken(r)
		if tok == "" {
			httpx.Error(w, r, apperr.Unauthenticated("Missing bearer token"))
			return
		}
		p, err := a.Authenticate(r.Context(), tok)
		if err != nil {
			httpx.Error(w, r, err)
			return
		}
		h(w, r.WithContext(With(r.Context(), p)), p)
	}
}
