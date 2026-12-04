package identity

import (
	"regexp"
	"strings"

	"pingo/server/internal/apperr"
)

// usernamePattern mirrors the CHECK constraint on usernames.normalized (FR-ID-02):
// 3–30 chars of a–z 0–9 _ . ; no leading/trailing dot; no consecutive dots.
var usernamePattern = regexp.MustCompile(`^[a-z0-9_][a-z0-9_.]{1,28}[a-z0-9_]$`)

// reserved names cannot be registered (FR-ID-03). Prefix matches use a trailing '*'.
var reserved = []string{
	"admin", "administrator", "root", "system", "support", "help", "security", "moderator", "mod",
	"staff", "official", "team", "pingo*", "chatly*", "api", "www", "null", "undefined", "me", "you",
	"everyone", "here", "settings", "about", "privacy", "terms", "abuse", "report",
}

// NormalizeUsername lowercases and trims. Unicode is rejected by validation, not folded,
// which avoids homoglyph impersonation.
func NormalizeUsername(s string) string { return strings.ToLower(strings.TrimSpace(s)) }

// ValidateUsername checks a normalized username against the rules and reserved list.
func ValidateUsername(n string) error {
	if !usernamePattern.MatchString(n) || strings.Contains(n, "..") {
		return &apperr.Error{Status: 422, Code: "invalid_username",
			Detail: "Usernames are 3–30 characters: letters, numbers, underscores and single dots (not at the start or end)."}
	}
	if IsReserved(n) {
		return apperr.Conflict("username_unavailable", "That username is not available")
	}
	return nil
}

// IsReserved reports whether n is on the reserved list.
func IsReserved(n string) bool {
	for _, r := range reserved {
		if strings.HasSuffix(r, "*") {
			if strings.HasPrefix(n, strings.TrimSuffix(r, "*")) {
				return true
			}
		} else if n == r {
			return true
		}
	}
	return false
}
