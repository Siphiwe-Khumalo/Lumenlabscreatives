# Chatly — Development Roadmap

| | |
|---|---|
| Status | Phase 0 baseline — v0.1. Durations are rough planning estimates for a team of ~4–6 engineers (2 mobile, 2 backend, 1 Rust/crypto, shared QA/design); they are **not commitments**. |

```mermaid
flowchart LR
    P0[Phase 0<br/>Foundation] --> S[Validation spikes<br/>S-1…S-6] --> P1[Phase 1<br/>Identity] --> P2[Phase 2<br/>E2EE messaging + offline]
    P2 --> BETA{{Closed beta gate}}
    P2 --> P3[Phase 3<br/>Stories] --> P4[Phase 4<br/>Communities] --> P5[Phase 5<br/>Calls] --> P6[Phase 6<br/>Audits, hardening, release]
    P6 --> V1{{v1.0 public release}}
```

## Phase 0 — Product foundation and architecture ✅ (this deliverable)

- **Objectives:** requirements, architecture, security model, data model, API, risks, roadmap, repo conventions.
- **Deliverables:** `docs/*`, `README.md`, `CLAUDE.md`, `.env.example`, validation scripts.
- **Acceptance:** documents internally consistent (cross-check table SYSTEM_ARCHITECTURE §10); schema loads in PostgreSQL; open decisions listed with owners.
- **Exit blockers to Phase 1:** see [Phase 1 readiness checklist](#implementation-readiness-checklist).

## Phase 1 pre-work: validation spikes

Time-boxed (1–2 weeks each), throwaway code in `spikes/` branch, each ends with a written result appended to ARCHITECTURAL_DECISIONS.

| Spike | Question | Pass criteria | Blocks |
|---|---|---|---|
| S-1 | Flutter ↔ Rust core via flutter_rust_bridge on Android + iOS, incl. calling core from Swift NSE | Round-trip async calls + streams; release builds on both; binary size delta measured; NSE memory < 20 MB doing an OpenMLS decrypt | ADR-003 |
| S-2 | SQLCipher DB shared between app and iOS NSE (App Group, file locks, WAL) | No corruption in 10k concurrent write/read cycles; NSE completes within budget | ADR-003, OD-15 |
| S-3 | Glass rendering performance | G1+G2 surfaces at 60 fps on reference low-end Android and older iPhone; fallback switch works | UI §5 |
| S-4 | OpenMLS group ops cost on mobile | Commit add/remove for 256-member/600-device group < 500 ms on mid-range device; state size measured | OD-17, OD-05 |
| S-5 | LiveKit Flutter SDK with custom frame-key provider + CallKit/ConnectionService | 1:1 and 4-party E2EE call works; reconnect after network switch | ADR-011, OD-04 |
| S-6 | Go WebSocket gateway capacity | 20k connections/instance at < 2 GB RAM, p99 fan-out < 100 ms | NFR-10 |

S-1, S-2 must pass before Phase 2; S-3 before Phase 1 UI work is finalised; S-4 before Phase 2 group work; S-5 before Phase 5; S-6 during Phase 1.

## Phase 1 — Identity, authentication and profiles (~8–10 weeks)

- **Objectives:** repo scaffolding, CI, local dev stack; registration/login/recovery; devices & linking (without E2EE conversations yet); profiles & privacy settings; design system foundations.
- **Dependencies:** OD-02, OD-08 (hosting), OD-12 (brand basics), OD-16; spikes S-1, S-3, S-6.
- **Deliverables:** `server/` (identity, devices, keys, platform modules; migrations for identity tables); `core/` (keys, store, net); `apps/mobile/` (onboarding, profile, devices, settings, design tokens); `infra/compose.yaml`; CI pipelines (lint, test, licence gate); OpenAPI for Phase 1 endpoints.
- **Acceptance:** J1 steps 1–4 and J7 (recovery) work end-to-end on Android & iOS against staging; device revocation invalidates tokens within 1 s; username rules enforced server + client; account deletion completes; all endpoints rate-limited; no secrets in repo (secret scanner in CI).
- **Testing:** unit + integration (testcontainers Postgres/Redis), API contract tests vs OpenAPI, Argon2 parameter benchmark, widget/golden tests for components, accessibility checks on onboarding.
- **Risks:** R-05 (bot registration), R-07 (recovery UX), R-03 (FFI complexity).

## Phase 2 — Encrypted messaging and offline synchronisation (~14–18 weeks)

- **Objectives:** MLS conversations (1:1, groups, self-group), delivery service, outbox/sync engine, media, receipts, typing, reactions, edits, deletes, search, push, message requests, history transfer at linking.
- **Dependencies:** OD-01 external review done; OD-10, OD-11, OD-17; S-1, S-2, S-4 passed.
- **Deliverables:** delivery/conversations/media/notifications modules; `core::sync`, `core::crypto::mls`, `core::media`; chat UI; NSE + Android background worker.
- **Acceptance:** MVP criteria in PRD §7.1; AC-SEC-1/2; AC-OFF-1.
- **Testing:** property-based sync simulation, network chaos tests (toxiproxy), MLS test vectors, fuzzing of server-side MLS framing parser and protobuf handlers, physical-device offline journeys, load test of submit path.
- **Risks:** R-01, R-02, R-04, R-06, R-11.
- **→ Closed beta gate.**

## Phase 3 — Stories (~5–6 weeks)

- **Objectives:** photo/video/text stories, audiences, expiry, viewers, reactions/replies via DM.
- **Dependencies:** Phase 2 messaging (key fan-out), OD-14.
- **Acceptance:** story never retrievable by non-audience accounts (authz tests); expiry ≤ 24 h + 1 h purge verified; restricted stories ciphertext-only on server (canary test); public stories labelled.
- **Testing:** authz matrix tests, expiry job tests with fake clock, media pipeline perf on low-end devices.
- **Risks:** R-08 (moderation of public stories), metadata exposure of audience.

## Phase 4 — Communities (~10–12 weeks)

- **Objectives:** public/private communities, discovery, join flows, roles/permissions, channels, announcements, moderation tools, reports, audit log.
- **Dependencies:** ADR-012 signed off; OD-05, OD-06 decided; Trust & Safety process staffed.
- **Acceptance:** permission matrix fully tested (role × channel override × action); public channel sequencing handles 200 msgs/s burst; private community MLS channel with 1,000 members passes S-4-style benchmark; moderation actions audited.
- **Testing:** permission property tests, load tests on hot channels, abuse scenario tests.
- **Risks:** R-12 (hot channels), R-08/R-14 (moderation & regulation).

## Phase 5 — Voice and video calls (~10–12 weeks)

- **Objectives:** 1:1 and group calls, CallKit/ConnectionService, E2EE frame encryption, call history, reconnection.
- **Dependencies:** S-5 passed; OD-04, OD-18 (cost); LiveKit infra.
- **Acceptance:** FR-CALL-01…07; call setup p95 < 3 s; recovery after network switch < 15 s; E2EE verified (SFU sees only encrypted frames — tested by recording at SFU); battery/thermal limits on 30-min video call.
- **Testing:** device matrix, network emulation (loss/jitter), TURN-only paths, CallKit edge cases (DND, Bluetooth, lock screen).
- **Risks:** R-10 (platform call policies), R-09 (bandwidth cost).

## Phase 6 — Security audits, testing, optimisation, release (~8–12 weeks)

- **Objectives:** external crypto audit (code), application & mobile pentest (MASVS), infra pentest, performance optimisation, store compliance, privacy policy/ToS, runbooks, on-call, beta → v1.0.
- **Acceptance:** no open critical/high findings; NFR-04/05/06/09/10 met; store submissions approved; incident runbooks rehearsed; backup restore drill done.
- **Risks:** audit findings requiring protocol changes (schedule buffer of 4 weeks).

---

## Implementation readiness checklist

Must be complete before Phase 1 coding starts. ☐ = open, ☑ = done in Phase 0.

**Documentation & decisions**
- ☑ Product requirements with IDs and MVP definition
- ☑ Architecture, database, security, offline sync, API, UI system, testing, deployment, risk docs
- ☑ ADR log with open decisions and owners
- ☐ Product owner sign-off on ADR-012 (non-E2EE public spaces) and ADR-014 (recovery model)
- ☐ OD-02 recovery channels decided
- ☐ OD-08 hosting provider / launch markets / data residency decided (legal input)
- ☐ OD-09 minimum age decided
- ☐ OD-12 brand basics (font, accent colour, app icon) approved
- ☐ OD-16 username policy confirmed

**People & process**
- ☐ External cryptographer engaged for ADR-004 design review (needed before Phase 2, book now — lead times are long)
- ☐ Code ownership (CODEOWNERS) and review rules agreed
- ☐ Apple Developer & Google Play developer accounts in company name; Firebase project; bundle IDs reserved
- ☐ Domain names and TLS certificates; trademark search for "Chatly" in launch markets (**R-15**)

**Engineering environment**
- ☐ Remote Git hosting repository created and this repo pushed
- ☐ Flutter SDK (pinned), Android SDK, Xcode/macOS build capability (none available in the Phase 0 environment)
- ☐ CI runners (Linux + macOS)
- ☐ Secrets manager chosen; `.env.example` reviewed
- ☐ Spikes S-1, S-3, S-6 scheduled (S-2, S-4 before Phase 2)

## Changes to this roadmap

Any change to phase scope requires updating PRD requirement IDs and this file in the same PR.
