# Pingo — Development Roadmap

| | |
|---|---|
| Status | v0.2 (2026-12-04) — re-planned after Phases 1–3 were built on the interim build, with the Phase 4/5 brief incorporated. Earlier numbering (3 Stories, 4 Communities, 5 Calls, 6 Release) is replaced below. Durations are rough planning estimates for a team of ~4–6 engineers (2 mobile, 2 backend, 1 Rust/crypto, shared QA/design); they are **not commitments**. |

```mermaid
flowchart LR
    P0[Phase 0<br/>Foundation ✅] --> P1[Phase 1<br/>Identity ✅*] --> P2[Phase 2<br/>1:1 messaging ✅*] --> P3[Phase 3<br/>Complete messaging ✅*]
    P3 --> P4[Phase 4<br/>Social: status, media quality, communities]
    P3 --> P5F[Phase 5 foundation<br/>Rust core, outbox, MLS]
    P4 --> P5[Phase 5<br/>Platform completion]
    P5F --> P5
    P5 --> BETA{{Closed beta gate}} --> RG[Release hardening<br/>audits, pentests, stores] --> V1{{v1.0}}
```
\* built on the interim, non-E2EE `plain-v0` build (ADR-021, ADR-022); web-tested only.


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
| S-7 | On-device media processing (ADR-024) | HD image and 1080p video targets met on low-end Android and older iPhone with platform codecs; 1-min 1080p video prepared ≤ 1× real time; memory within limits | ADR-024, Phase 4B |
| S-6 | Go WebSocket gateway capacity | 20k connections/instance at < 2 GB RAM, p99 fan-out < 100 ms | NFR-10 |

S-1, S-2 must pass before Phase 5B/5C; S-3 before UI is finalised; S-4 before 5C group work; S-5 before 5E; S-6 before beta; S-7 before 4B implementation.

## Phases 1–3 — as built (interim, pre-E2EE) ✅*

| Phase | Delivered | Verified | Deviations / carried forward |
|---|---|---|---|
| 1 — Identity | Username + password accounts (Argon2id + pepper), sessions with rotating refresh tokens, profiles, user search | Go integration tests; browser E2E | No phone verification, recovery key, device keys (→ Phase 5A/5G) |
| 2 — 1:1 messaging | Message requests, real-time delivery over WebSocket, history, sent/delivered | Go tests, Flutter tests, 2-user browser E2E | `plain-v0` (server-readable), in-memory pending sends (→ 5B/5C) |
| 3 — Complete messaging | Groups, roles, invitations, replies, reactions, edit/delete, typing, read receipts, photos, documents, voice notes, in-chat search | Go tests, 22 Flutter tests, 3-user browser E2E (23 steps) | Server-side image re-encoding instead of original quality (→ 4B); server-side search (→ on-device, 5C); filesystem blob store (→ S3, 4B) |

**Not verified anywhere:** Android and iOS builds and on-device behaviour (no SDK/Xcode in the environment); CI (no remote). These remain gates before beta.

---

## Phase 4 — Social experience

Kept separate from Phase 5 as a deliverable with its own acceptance. Runs **in parallel with the Phase 5 foundation** if OD-23 is approved (ADR-026).

### 4A — Stories / Status
- **Scope:** FR-STO-01…13: text/photo/video statuses, multiple live updates, 24 h expiry, viewer lists, reactions and private replies via 1:1 chat, audiences (my contacts / only share with / except / public), default audience in privacy settings, mute/hide, delete, upload progress and recovery, viewed/unviewed history.
- **Dependencies:** OD-14, OD-21, ADR-012 sign-off (public statuses), 4B pipeline for media.
- **Deliverables:** `stories` module (tables `stories`, `story_audience`, `story_views`, `story_reactions` (public only), `status_mutes`), expiry/purge job, status bar + viewer + composer UI.
- **Acceptance:** non-audience accounts cannot list, fetch or infer a status (authorisation matrix tests); expiry ≤ 24 h and purge ≤ 1 h after (fake-clock tests); deletion propagates to viewers' devices; replies land in the 1:1 conversation; public statuses labelled "not end-to-end encrypted"; until 5C, private statuses carry the interim warning.
- **Risks:** R-08, R-24 (audience metadata), R-26.

### 4B — Media quality pipeline (critical)
- **Scope:** FR-MED-01…08, ADR-024: HD and Original modes, originals vs delivery copies, on-device image/video processing with platform codecs, renditions + adaptive playback, thumbnails/blurhash, resumable multipart uploads, S3-compatible storage + CDN, device cache and auto-download rules.
- **Dependencies:** spike **S-7**; OD-22; storage/CDN provider choice (part of OD-08, **purchase approval**).
- **Deliverables:** `core::media` (or Dart interim) processing + upload engine; `media` module with `media_objects` / `media_variants`; public-media transcoding worker (FFmpeg, server only); quality test suite (TESTING_STRATEGY §11).
- **Acceptance:** all ADR-024 §7 criteria met on reference Android and iOS devices across Wi-Fi / 4G / 3G / lossy profiles, using a fixed corpus of real photos (HDR, panoramas, portraits, low light, screenshots, HEIC) and videos (4K60, portrait, slow motion, high motion); original mode byte/pixel-identical; interrupted uploads (network loss, app kill, reboot) resume without duplicates.
- **Risks:** R-09 (bandwidth/storage cost), R-25 (on-device transcoding on low-end phones).

### 4C — Communities
- **Scope:** FR-COM-01…12: public/private communities with description and image, discovery and search (public only), join modes with approval, invitations, roles (owner/admin/moderator/member/custom), channels and announcement channels, per-channel permissions, reporting and moderation queue, removal/ban/block, audit log.
- **Dependencies:** ADR-012 sign-off; OD-05, OD-06; a Trust & Safety process and staff.
- **Acceptance:** permission matrix fully tested (role × channel override × action); public channel handles 200 msg/s burst; public/private label on every surface; private content never appears in search or discovery; moderation actions audited.
- **Risks:** R-08, R-12, R-14.

**Phase 4 exit:** all of the above on web + **real Android and iOS devices**, multi-user E2E for each feature, docs and API spec updated.

---

## Phase 5 — Platform completion

Sub-phases can overlap; 5B and 5C start as the "Phase 5 foundation" during Phase 4 (ADR-026).

### 5A — Account identity and anti-spam
- **Scope:** FR-ID-01, 14…20; ADR-023: phone OTP at registration, private phone storage (HMAC lookup + encrypted value), username-only discovery, OTP/registration rate limits, attestation + proof-of-work, SMS-pumping controls, risk scoring, new-account limits, account reporting/blocking, session list and sign-out-all, phone-number change, recycled-number handling, migration of existing accounts (OD-25).
- **Dependencies:** OD-19 (**provider purchase**), OD-20, OD-08 (launch countries), Google Play / Apple developer accounts for attestation.
- **Acceptance:** a phone number is never returned by any API to another account (API-wide test) nor present in logs (log scan); OTP brute force blocked (≤ 5 attempts); scripted mass registration from one IP/ASN/prefix is throttled; OTP spend alarm fires in staging; phone change and recycled-number flows tested end-to-end.

### 5B — Offline messaging and synchronisation
- **Scope:** FR-OFF-01…08 (OFFLINE_SYNC): durable SQLCipher outbox, automatic drain on reconnect, retries with backoff, idempotent sends, per-conversation ordering, edit/delete collapse, multi-device convergence, clear queued/sent/delivered/read states.
- **Dependencies:** spikes S-1, S-2; OD-15.
- **Acceptance:** AC-OFF-1 (≥ 10,000-iteration property test); J2 passes on physical Android and iOS including **force-close and device reboot** with queued text, media and reactions.

### 5C — End-to-end encryption
- **Scope:** FR-E2E-01…05: MLS 1:1 and groups (OpenMLS in the Rust core), signed device lists, multi-device, key rotation, device verification, encrypted attachments (ADR-010/024), encrypted private statuses (ADR-018), on-device search (ADR-017), encrypted backup design (OD-03), `plain-v0` retired.
- **Dependencies:** OD-01; **external cryptographer review of the design before implementation** and code audit before release; S-4.
- **Acceptance:** AC-SEC-1/2 (no plaintext canary in DB, object storage or logs); interoperability tests Android ↔ iOS ↔ multi-device; MLS test vectors; **independent review completed with no open high/critical findings before any claim that encryption is operational**.

### 5D — Push notifications
- **Scope:** FR-PUSH-01…04, ADR-013: FCM + APNs content-free payloads, NSE / Android background decrypt, notification categories and settings, PushKit for calls.
- **Dependencies:** 5C (on-device decrypt), Apple Developer Program + Firebase project (**accounts — approval**).
- **Acceptance:** payload inspection test proves no content/identifiers; notifications arrive on physical devices in foreground, background and killed states.

### 5E — Voice and video calls
- **Scope:** FR-CALL-01…07: 1:1 and group voice/video, CallKit / ConnectionService ringing, history, mute/speaker/camera switch, quality adaptation, reconnection, E2EE frames (ADR-011).
- **Dependencies:** S-5; OD-04, OD-18; LiveKit + TURN hosting (**cost approval**).
- **Acceptance:** setup p95 < 3 s; recovery after Wi-Fi↔LTE switch < 15 s; acceptable quality at 3 % loss / 300 ms RTT; SFU recording shows only encrypted frames; 30-min video call within battery/thermal limits on reference devices.

### 5F — Chat personalisation
- **Scope:** FR-APP-01…07, ADR-025: wallpaper library, custom wallpapers with crop/preview, per-conversation and global themes (bubble/accent/background), light/dark variants, reset, encrypted cross-device sync.
- **Dependencies:** OD-24 (wallpaper licensing); 5C for sync.
- **Acceptance:** automated contrast checks on every theme × wallpaper × light/dark combination (≥ 4.5:1 text); golden tests; settings survive reinstall via sync.

### 5G — Account recovery and privacy
- **Scope:** FR-PRIV-01…06: recovery key + phone flows, device removal, account deletion, data export, privacy settings, blocking/reporting, retention jobs (OD-10).
- **Dependencies:** designed **together with 5C** (ADR-014, ADR-023, OD-02, OD-03).
- **Acceptance:** J7 passes on physical devices; phone-only recovery cannot read old messages and triggers a visible key change; deletion and export verified against the data map.

**Phase 5 exit / closed beta gate:** PRD §7.1 criteria.

---

## Release hardening (formerly "Phase 6")

External crypto code audit, application and mobile pentests (MASVS), infrastructure pentest, load test (NFR-10), store compliance, privacy policy/ToS, runbooks and on-call, backup-restore drill. No open critical/high findings before v1.0.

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
- ☐ Domain names and TLS certificates; trademark search for "Pingo" in launch markets (**R-15**)

**Engineering environment**
- ☐ Remote Git hosting repository created and this repo pushed
- ☐ Flutter SDK (pinned), Android SDK, Xcode/macOS build capability (none available in the Phase 0 environment)
- ☐ CI runners (Linux + macOS)
- ☐ Secrets manager chosen; `.env.example` reviewed
- ☐ Spikes S-1, S-3, S-6 scheduled (S-2, S-4 before Phase 2)

### Approvals and purchases needed for Phases 4–5

None of these will be bought, registered or published without explicit approval.

- ☐ OD-23 Phase 4/5 sequencing (ADR-026) — **blocks Phase 4 planning**
- ☐ OD-19 SMS/OTP provider, countries and monthly budget (paid)
- ☐ Object storage + CDN provider (paid; part of OD-08)
- ☐ LiveKit/TURN hosting for calls (paid; OD-04, OD-18)
- ☐ Apple Developer Program, Google Play Console, Firebase project (accounts/paid)
- ☐ External cryptographer and security auditors (paid)
- ☐ OD-24 wallpaper photography licence (may be paid)
- ☐ OD-21, OD-22, OD-20, OD-25 product decisions
- ☐ Android/iOS device lab (real devices) and macOS build capability

## Changes to this roadmap

Any change to phase scope requires updating PRD requirement IDs and this file in the same PR.
