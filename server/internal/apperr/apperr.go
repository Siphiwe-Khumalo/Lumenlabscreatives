// Package apperr defines typed application errors that map to RFC 9457 problem responses.
package apperr

import (
	"errors"
	"net/http"
)

// Error is a client-facing error. Detail must never contain secrets or message content.
type Error struct {
	Status    int
	Code      string
	Detail    string
	Retryable string // "", "yes", "refresh", "resync", "after"
	Fields    map[string]string
}

func (e *Error) Error() string { return e.Code + ": " + e.Detail }

func newErr(status int, code, detail string) *Error {
	return &Error{Status: status, Code: code, Detail: detail}
}

func Invalid(code, detail string) *Error { return newErr(http.StatusUnprocessableEntity, code, detail) }
func BadRequest(detail string) *Error {
	return newErr(http.StatusBadRequest, "invalid_request", detail)
}
func Unauthenticated(detail string) *Error {
	e := newErr(http.StatusUnauthorized, "unauthenticated", detail)
	e.Retryable = "refresh"
	return e
}
func Forbidden(code, detail string) *Error { return newErr(http.StatusForbidden, code, detail) }
func NotFound(detail string) *Error        { return newErr(http.StatusNotFound, "not_found", detail) }
func Conflict(code, detail string) *Error  { return newErr(http.StatusConflict, code, detail) }
func TooLarge(detail string) *Error {
	return newErr(http.StatusRequestEntityTooLarge, "too_large", detail)
}
func RateLimited() *Error {
	e := newErr(http.StatusTooManyRequests, "rate_limited", "Too many requests, slow down")
	e.Retryable = "after"
	return e
}

// As extracts an *Error from err.
func As(err error) (*Error, bool) {
	var e *Error
	ok := errors.As(err, &e)
	return e, ok
}
