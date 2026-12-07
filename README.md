# Pingo

**Stay close. Stay connected.**

> Product name changed from "Chatly" to **Pingo** on 2026-12-04, pending trademark clearance (RISK R-15).

Pingo is a conversation-first social messaging platform for Android and iOS: username-based discovery with verified but private phone numbers (planned, Phase 5), end-to-end encrypted private conversations (planned, Phase 5), dependable offline behaviour, stories, communities and calls — with no follower system and no engagement ranking.

> **Project status: Phases 1–3 implemented.** Working and tested (web build + real server): registration/login with usernames, sessions, profiles, user search, 1:1 conversations with message requests, groups (invitations, roles, name/photo, add/remove/leave), replies, reactions, edit and delete-for-everyone, typing indicators, sent/delivered/read receipts, photos, documents, voice notes, and search within a conversation. **Messages and attachments are NOT end-to-end encrypted yet; the server can read them** (see [ADR-021](docs/ARCHITECTURAL_DECISIONS.md#adr-021-interim-implementation-choices-for-the-first-functional-build-pre-e2ee) and [ADR-022](docs/ARCHITECTURAL_DECISIONS.md#adr-022-phase-3-messaging-features-on-the-interim-plain-v0-build)); the app says so in every chat. Stories, communities, calls, push, offline queueing and E2EE are **not implemented**. Everything else in `docs/` describes the target design, not current features.

## Documentation

| Document | Contents |
|---|---|
| [Product requirements](docs/PRODUCT_REQUIREMENTS.md) | Vision, users, requirement IDs, journeys, boundaries, MVP & acceptance criteria |
| [System architecture](docs/SYSTEM_ARCHITECTURE.md) | Components, mobile & backend architecture, flows, infra, scalability |
| [Architectural decisions](docs/ARCHITECTURAL_DECISIONS.md) | ADR log, **open decisions**, contradictions found in the brief |
| [Security architecture](docs/SECURITY_ARCHITECTURE.md) | Threat model, keys, MLS E2EE, multi-device, recovery, metadata, abuse |
| [Offline sync](docs/OFFLINE_SYNC.md) | Outbox, sync protocol, ordering, idempotency, conflicts, failure cases |
| [Database design](docs/DATABASE_DESIGN.md) | PostgreSQL schema (validated), retention, client DB |
| [API specification](docs/API_SPECIFICATION.md) | REST, WebSocket frames, errors, encrypted vs server-readable fields |
| [UI design system](docs/UI_DESIGN_SYSTEM.md) | Tokens, glass surfaces & budgets, accessibility, motion |
| [Development roadmap](docs/DEVELOPMENT_ROADMAP.md) | Phases 0–6, spikes, **implementation readiness checklist** |
| [Testing strategy](docs/TESTING_STRATEGY.md) | Test pyramid, sync simulation, security testing, CI gates |
| [Deployment strategy](docs/DEPLOYMENT_STRATEGY.md) | Environments, rollout, secrets, mobile releases, observability |
| [Risk register](docs/RISK_REGISTER.md) | Scored risks with mitigations |

## Recommended architecture (summary)

- **Mobile:** Flutter UI + shared **Rust core** (`pingo_core`: OpenMLS, SQLCipher, sync engine) via flutter_rust_bridge; native Swift/Kotlin for push extension and call integration. *(ADR-002/003 — needs validation spikes)*
- **E2EE:** **MLS (RFC 9420) via OpenMLS** for all private conversations, multi-device and call keys. *(ADR-004 — proposed, needs external cryptographer review)*
- **Backend:** Go modular monolith, PostgreSQL (system of record + River job queue), Redis for ephemeral state only, S3-compatible storage for ciphertext media, REST + WebSocket/Protobuf.
- **Calls:** WebRTC, self-hosted LiveKit SFU, frame encryption keyed from MLS. *(ADR-011 — proposed)*
- **Honest boundaries:** public community channels and public stories are *not* E2EE and are labelled; message search is on-device only; no delivery without network connectivity.

## Repository layout

```
pingo/
├── server/      Go modular monolith `pingod` (identity, conversations, realtime) + goose migrations
├── apps/mobile/ Flutter app (Android, iOS; web build used for browser E2E tests)
├── tools/       Dev scripts (local Postgres, dev server), doc/schema checks, browser E2E test
├── infra/       compose.yaml (PostgreSQL) — untested here, no Docker daemon available
├── docs/        Product, architecture, security and design documentation
├── core/        Rust core — not started (spike S-1)
└── proto/       Protobuf schemas — not started (JSON frames for now, ADR-021)
```

## Running locally

```bash
tools/dev-postgres.sh start        # PostgreSQL 16 in .devdata/ on :5432 (or: docker compose -f infra/compose.yaml up -d)
tools/dev-server.sh                # API on :8080; generates a local password pepper; runs migrations
```

```bash
cd apps/mobile
flutter run --dart-define=PINGO_API_URL=http://10.0.2.2:8080      # Android emulator → host machine
flutter run --dart-define=PINGO_API_URL=http://localhost:8080     # iOS simulator
```

Note: iOS blocks plain `http://` to anything other than localhost. Device builds need an HTTPS API URL.

**Attachment storage.** Photos, documents and voice notes are stored as files under `PINGO_MEDIA_DIR` (default `.devdata/media` for local/test; **required** in other environments), never in PostgreSQL. Back up and protect this directory with the database; it must be on a single host (one API instance). `PINGO_MAX_UPLOAD_BYTES` caps request bodies (default 25 MiB). Unsent uploads are deleted after 24 h. There are no public URLs: every download is authenticated and membership-checked.

## Tests

| Suite | Command | Result (2026-12-04, this environment) |
|---|---|---|
| Go unit + integration (real PostgreSQL: auth, refresh-token reuse, profiles, search, messaging, idempotency, WebSocket, rate limiting, log-leak canary; Phase 3: groups/roles/invitations, replies, reactions, edit/delete + audit, typing, read receipts, attachment validation/authorization/EXIF stripping, message search) | `cd server && PINGO_TEST_DATABASE_URL=postgres://pingo:pingo_dev_password@127.0.0.1:5432/pingo?sslmode=disable go test -race -count=1 ./...` | ✅ pass |
| Flutter analyze + unit/widget tests | `cd apps/mobile && flutter analyze && flutter test` | ✅ no issues, 22/22 |
| Browser end-to-end: three users in Chromium against the real server. 1:1: register → search → message request → live delivery → delivered → accept → reply → reload → logout/login. Groups: create + invite → join → group message → read receipts → typing → reply → reaction → edit → delete → photo → document → voice note (fake microphone) → search + jump → admin removes member → 1:1 still works | see header of `tools/e2e/web_e2e.cjs` | ✅ pass, 23 steps ([screenshots](docs/screenshots/)) |
| Android / iOS builds and on-device runs | — | ❌ **Not tested.** No Android SDK, Xcode or macOS in this environment |
| CI workflow (`.github/workflows/ci.yml`) | — | ⚠️ Written, not yet run (no remote repository) |

## Phase 0 validation

| Check | Command | Result (2026-12-04) |
|---|---|---|
| Schema loads in PostgreSQL 16 + 17 constraint tests reject invalid data for the intended reason | `sudo tools/validate_schema.sh` (needs PostgreSQL 16 server binaries) | ✅ 39 tables, 17/17 |
| Colour token contrast (18 pairs, ≥ 4.5:1) | `python3 tools/check_contrast.py` | ✅ 18/18 |
| Required docs present, relative links/anchors resolve, every ADR/OD/R id referenced is defined | `python3 tools/check_docs.py` | ✅ |
| Mermaid diagram syntax | — | ⚠️ **Not machine-validated** (parser install was not permitted in the Phase 0 environment). Review rendering on GitHub. |

## Development environment (current)

Available: Go 1.24 (toolchain 1.26 auto-downloaded), Flutter 3.50.1 / Dart 3.14, PostgreSQL 16, Node 22 + Playwright/Chromium, Python 3.13, Docker CLI (daemon not running).
**Missing:** Android SDK, Xcode/macOS, so mobile builds cannot be verified here.

## Configuration

Copy `.env.example` to `.env` for local development. Never commit secrets.

## Licence

Proprietary — to be decided by the company. Third-party dependencies must pass the licence policy in [SYSTEM_ARCHITECTURE § 7](docs/SYSTEM_ARCHITECTURE.md#7-external-dependencies).
