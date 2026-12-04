# CLAUDE.md — Persistent instructions for working on Chatly

You are working on **Chatly**, a username-only, end-to-end encrypted, offline-capable social messaging app (Flutter + Rust core + Go backend). Read this file fully before any change.

## Current phase

**Phase 0 complete (documentation only). Next: validation spikes S-1…S-6, then Phase 1 (identity, auth, profiles).** Check [docs/DEVELOPMENT_ROADMAP.md](docs/DEVELOPMENT_ROADMAP.md) for the active phase and its readiness checklist before starting work. Do not implement features from later phases.

## Source of truth

1. [docs/ARCHITECTURAL_DECISIONS.md](docs/ARCHITECTURAL_DECISIONS.md) — ADRs and **open decisions (OD-nn)**. Never silently resolve an open decision in code; ask, or write a proposed ADR.
2. [docs/PRODUCT_REQUIREMENTS.md](docs/PRODUCT_REQUIREMENTS.md) — requirement IDs (`FR-…`, `NFR-…`). Reference them in PRs and tests.
3. Other docs in `docs/`. If code and docs disagree, stop and flag it; update docs in the same PR as the change.

## Non-negotiable rules

- **Never store or log plaintext of private content on the server.** E2EE payloads are opaque `bytea`/`bytes`. Server-readable public content lives only in `public_*` tables (ADR-012).
- **Never invent cryptography.** Use OpenMLS, platform keystores, and standard primitives via reviewed libraries. Any change under `core/src/crypto` or to key handling needs a security reviewer.
- **Never hardcode secrets.** Config via environment variables; update `.env.example` (with empty/placeholder values) when adding config.
- **Never log** message bodies, ciphertext, tokens, keys, passwords, push tokens, or recovery material.
- **No follower / popularity mechanics** of any kind (ADR-016).
- **Push payloads contain no content or identifiers** (ADR-013).
- **Idempotency:** every mutating API takes a client-generated UUIDv7; ordering uses server `seq`, never device clocks (ADR-008).
- **Encrypt at send time** (ADR-019).
- **Licences:** no GPL/AGPL code in the mobile binary without written approval (e.g. libsignal is AGPL).
- **Modular monolith:** a Go module only touches its own tables and calls other modules via their `api.go` interface (ADR-005). No new services without an ADR (ADR-020).
- **Dependencies:** justify every new dependency in the PR description; prefer the standard library.

## Honesty rules

- Do not claim a feature works unless it is implemented **and** tested; state what was tested and how.
- Mark assumptions as `[Assumption]` and unresolved items as open decisions.
- Do not build placeholder screens or fake functionality to make progress look complete.
- Do not promise offline delivery without a network path (no Bluetooth/Wi-Fi Direct in scope).

## Engineering workflow

- Inspect existing files before editing; never overwrite work you don't understand.
- Small PRs, one concern each, with tests. Branch from `main`; never commit directly to `main` once a remote exists.
- Tests: see [docs/TESTING_STRATEGY.md](docs/TESTING_STRATEGY.md). Sync and crypto-integration code require property-based tests.
- Run the Phase 0 checks after editing docs or the schema:
  - `python3 tools/check_docs.py`
  - `python3 tools/check_contrast.py` (after changing colour tokens — keep the table in `UI_DESIGN_SYSTEM.md` and the script in sync)
  - `tools/validate_schema.sh` (after changing DDL in `DATABASE_DESIGN.md`; needs PostgreSQL 16 binaries)
- New architectural decision ⇒ append an ADR (never renumber); new risk ⇒ add to RISK_REGISTER.

## Planned layout & conventions (from Phase 1)

| Path | Language | Conventions |
|---|---|---|
| `server/` | Go | `cmd/chatlyd`, `internal/<module>/{api.go,service.go,store.go,http.go}`, `sqlc` queries, `goose` migrations, `gofmt`, `staticcheck`, `gosec` |
| `core/` | Rust | workspace; `cargo fmt`, `clippy -D warnings`, `cargo deny`; no `unsafe` outside `ffi` crate |
| `apps/mobile/` | Dart | feature-first `lib/features/<f>/{data,domain,presentation}`, Riverpod, go_router, design tokens only via `design_system/`; `dart analyze` strict |
| `proto/` | Protobuf | `buf lint` + `buf breaking` |

## Environment notes

The Phase 0 environment had no Flutter, Android SDK or Xcode, and the Docker daemon was not running. Mobile builds cannot be verified there; say so rather than guessing.
