# Pingo

**Stay close. Stay connected.**

> Product name changed from "Chatly" to **Pingo** on 2026-12-04, pending trademark clearance (RISK R-15).

Pingo is a conversation-first social messaging platform for Android and iOS: username-only identity, end-to-end encrypted private conversations, dependable offline behaviour, stories, communities and calls — with no follower system and no engagement ranking.

> **Project status: Phase 0 (foundation) complete as documentation. No application code exists yet.** Nothing described in `docs/` is implemented. Do not read the documents as claims of working features.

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
├── docs/        Phase 0 documentation (present)
├── tools/       Validation scripts (present)
├── apps/mobile/ Flutter app            — created in Phase 1
├── core/        Rust core              — created in Phase 1 (spike S-1 first)
├── server/      Go modular monolith    — created in Phase 1
├── proto/       Protobuf schemas       — created in Phase 1
└── infra/       Local compose + IaC    — created in Phase 1
```

## Phase 0 validation

| Check | Command | Result (2026-12-04) |
|---|---|---|
| Schema loads in PostgreSQL 16 + 11 constraint tests reject invalid data for the intended reason | `sudo tools/validate_schema.sh` (needs PostgreSQL 16 server binaries) | ✅ 33 tables, 11/11 |
| Colour token contrast (18 pairs, ≥ 4.5:1) | `python3 tools/check_contrast.py` | ✅ 18/18 |
| Required docs present, relative links/anchors resolve, every ADR/OD/R id referenced is defined | `python3 tools/check_docs.py` | ✅ |
| Mermaid diagram syntax | — | ⚠️ **Not machine-validated** (parser install was not permitted in the Phase 0 environment). Review rendering on GitHub. |

## Development environment (as inspected in Phase 0)

Available: Go 1.24, Rust 1.97, PostgreSQL 16, Redis 7, Node 22, Python 3.13, Docker CLI (daemon not running).
**Missing:** Flutter/Dart, Android SDK, Xcode/macOS. These are required before Phase 1.

## Configuration

Copy `.env.example` to `.env` for local development. Never commit secrets.

## Licence

Proprietary — to be decided by the company. Third-party dependencies must pass the licence policy in [SYSTEM_ARCHITECTURE § 7](docs/SYSTEM_ARCHITECTURE.md#7-external-dependencies).
