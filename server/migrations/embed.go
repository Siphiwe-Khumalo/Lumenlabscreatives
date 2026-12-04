// Package migrations embeds the goose SQL migrations so pingod ships them in its binary.
package migrations

import "embed"

//go:embed *.sql
var FS embed.FS
