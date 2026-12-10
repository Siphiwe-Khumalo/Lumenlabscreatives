// Package official holds the identity of the built-in "Pingo ✓" account.
//
// The account has no username, email or password, so nobody can sign in as it or start a chat
// with it. Only the operator posts as it, from the admin page (PINGO_ADMIN_TOKEN).
package official

import "github.com/google/uuid"

// AccountID is the official account (seeded by migration 00024).
var AccountID = uuid.MustParse("01900000-0000-7000-8000-0000000000a1")
