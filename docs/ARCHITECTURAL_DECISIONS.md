# Pingo — Architectural Decisions

This file is the project's Architecture Decision Record (ADR) log plus the register of **open decisions**. It is the single source of truth for *why* the system looks the way it does.

**Statuses**

| Status | Meaning |
|---|---|
| **Accepted** | Decided; implement accordingly. Changing it requires a superseding ADR. |
| **Proposed** | Recommended by architecture; needs product-owner sign-off and/or a validation spike before it is relied on. |
| **Needs validation** | Accepted in direction but contingent on a named spike or external review. |
| **Superseded** | Replaced; kept for history. |

To add an ADR: append a new section with the next number, using the template at the end of this file. Never renumber.

---

## Summary

| ADR | Title | Status |
|---|---|---|
| [001](#adr-001-monorepo-with-clear-top-level-boundaries) | Monorepo with clear top-level boundaries | Accepted |
| [002](#adr-002-flutter-for-the-mobile-client-with-native-escape-hatches) | Flutter for the mobile client, with native escape hatches | Accepted |
| [003](#adr-003-shared-rust-core-for-cryptography-protocol-state-local-storage-and-sync) | Shared Rust core for cryptography, protocol state, local storage and sync | Needs validation (Spike S-1, S-2) |
| [004](#adr-004-mls-rfc-9420-via-openmls-as-the-e2ee-protocol) | MLS (RFC 9420) via OpenMLS as the E2EE protocol | Proposed (external cryptographer review) |
| [005](#adr-005-go-modular-monolith-backend) | Go modular monolith backend | Accepted |
| [006](#adr-006-postgresql-as-system-of-record-postgres-backed-job-queue-redis-for-ephemeral-state-only) | PostgreSQL as system of record; Postgres-backed job queue; Redis for ephemeral state only | Accepted |
| [007](#adr-007-restjson-for-operations-websocket--protobuf-for-real-time) | REST/JSON for operations, WebSocket + Protobuf for real-time | Accepted |
| [008](#adr-008-server-assigned-per-conversation-sequence-numbers-client-generated-uuidv7-ids) | Server-assigned per-conversation sequence numbers; client-generated UUIDv7 IDs | Accepted |
| [009](#adr-009-sqlcipher-encrypted-local-database-keys-in-platform-keystores) | SQLCipher encrypted local database, keys in platform keystores | Accepted |
| [010](#adr-010-client-side-encrypted-media-in-s3-compatible-storage) | Client-side encrypted media in S3-compatible storage | Accepted |
| [011](#adr-011-webrtc-with-self-hosted-livekit-sfu-mls-derived-frame-encryption) | WebRTC with self-hosted LiveKit SFU; MLS-derived frame encryption | Proposed (Spike S-5) |
| [012](#adr-012-public-community-channels-and-public-stories-are-not-e2ee) | Public community channels and public stories are not E2EE | Proposed (product sign-off) |
| [013](#adr-013-content-free-push-notifications) | Content-free push notifications | Accepted |
| [014](#adr-014-username-only-identity-with-account-signing-key-and-recovery-key) | Username-only identity with account signing key and recovery key | Proposed (OD-02) |
| [015](#adr-015-password-authentication-with-argon2id-device-keys-and-opaque-revocable-tokens) | Password authentication with Argon2id, device keys and opaque revocable tokens | Accepted (OPAQUE re-evaluated in Phase 6) |
| [016](#adr-016-no-follow-graph-connections-are-accepted-conversations) | No follow graph; connections are accepted conversations | Accepted |
| [017](#adr-017-message-search-is-on-device-only) | Message search is on-device only | Accepted |
| [018](#adr-018-restricted-audience-stories-use-a-per-story-key-fanned-out-over-11-e2ee-channels) | Restricted-audience stories use a per-story key fanned out over 1:1 E2EE channels | Proposed |
| [019](#adr-019-encrypt-at-send-time-not-at-compose-time) | Encrypt at send time, not at compose time | Accepted |
| [020](#adr-020-no-microservices-before-evidence) | No microservices before evidence | Accepted |
| [021](#adr-021-interim-implementation-choices-for-the-first-functional-build-pre-e2ee) | Interim implementation choices for the first functional build (pre-E2EE) | Accepted (interim) |
| [022](#adr-022-phase-3-messaging-features-on-the-interim-plain-v0-build) | Phase 3 messaging features on the interim plain-v0 build | Accepted (interim) |
| [023](#adr-023-verified-private-phone-number-plus-unique-username) | Verified private phone number plus unique username | Accepted in principle (product brief 2026-12-04); OD-19, OD-20 open |
| [024](#adr-024-media-quality-pipeline-originals-delivery-copies-and-adaptive-playback) | Media quality pipeline: originals, delivery copies and adaptive playback | Proposed (spike S-7) |
| [025](#adr-025-chat-personalisation-is-private-synced-user-data-with-enforced-readability) | Chat personalisation is private, synced user data with enforced readability | Proposed |
| [026](#adr-026-phase-4-and-phase-5-sequencing-around-e2ee) | Phase 4 and Phase 5 sequencing around E2EE | Proposed — needs approval (OD-23) |

---

## ADR-001: Monorepo with clear top-level boundaries

**Status:** Accepted · **Date:** 2026-12-04

**Context.** Pingo has four tightly coupled codebases: Flutter app, Rust core, Go server and shared wire schemas. Protocol changes typically touch all four in one change.

**Decision.** Single repository:

```
pingo/
├── apps/mobile/        Flutter application (UI, navigation, platform integration)
├── core/               Rust workspace: pingo_core (crypto, protocol, storage, sync) + FFI crate
├── server/             Go module: modular monolith (cmd/, internal/<module>/, migrations/)
├── proto/              Protobuf schemas (WebSocket frames, sealed envelopes) — source of truth
├── infra/              Local dev compose, IaC (OpenTofu), deployment manifests
├── tools/              Repo scripts (lint, codegen, doc checks)
├── docs/               Product and engineering documentation (this folder)
└── .github/workflows/  CI
```

**Consequences.** Atomic cross-cutting changes; one CI with path filters; must enforce per-directory ownership (CODEOWNERS) and keep build tooling isolated per language. Directories are created when their phase begins — Phase 0 deliberately contains only documentation.

---

## ADR-002: Flutter for the mobile client, with native escape hatches

**Status:** Accepted

**Context.** Requirement: Android and iOS simultaneously from a shared codebase, premium custom visual design.

**Options considered.**

| Option | For | Against |
|---|---|---|
| **Flutter (Dart)** | Single UI codebase; pixel-level control suits the custom glass design; Impeller renderer; mature FFI; strong test tooling (widget, golden, integration) | Blur (`BackdropFilter`) is GPU-expensive; Dart has **no audited Signal/MLS implementation**; background execution and call UIs still need native code |
| React Native | Large ecosystem; JS talent pool | Custom glass rendering less controllable; same crypto gap; bridge/JSI complexity |
| Native (Swift + Kotlin) | Best platform integration, best performance | ~2× UI cost; requirement explicitly asks for shared codebase |
| Kotlin Multiplatform + native UI | Shared logic, native UI | Still two UIs; iOS tooling less mature for this team profile |

**Decision.** Flutter for all UI and app-level logic. Native code (Swift/Kotlin) is accepted and planned for: iOS Notification Service Extension, PushKit/CallKit, Android ConnectionService/full-screen intents, background tasks, keystore access, share extensions.

**Consequences.** Team needs Dart + some Swift/Kotlin skills. The glass design must be engineered for performance (see [UI_DESIGN_SYSTEM § 5](UI_DESIGN_SYSTEM.md#5-frosted-glass-surfaces)). iOS builds require macOS CI runners.

---

## ADR-003: Shared Rust core for cryptography, protocol state, local storage and sync

**Status:** Needs validation — Spikes **S-1** (Flutter↔Rust FFI on both platforms incl. iOS extension) and **S-2** (shared encrypted DB between app and iOS NSE).

**Context.**
1. There is no audited Dart implementation of MLS or the Signal Protocol. The maintained, reviewed implementations (OpenMLS, libsignal) are in **Rust**.
2. Encrypted push notifications on iOS must be decrypted inside a **Notification Service Extension** (NSE), a separate process with a tight memory budget (historically ~24 MB) where running a Flutter engine is impractical. The NSE therefore needs crypto *and* access to the local key/message store without Dart.
3. The offline sync engine is the hardest-to-get-right logic in the product and must be testable headlessly, deterministically, and reusable by future desktop clients (OD-13).

**Decision.** Build `pingo_core` in Rust owning: device/account keys (via platform keystore callbacks), MLS group state (OpenMLS), the SQLCipher database, the outgoing queue and sync state machine, media encryption, and the wire protocol client. Dart talks to it through `flutter_rust_bridge` (typed async API + change streams). Swift (NSE) and Kotlin (background workers) call the same core through its C ABI / UniFFI.

**Alternatives.** (a) Dart owns DB (drift) and only crypto is in Rust → NSE cannot read/write the message store; notifications would be generic ("New message") and two DB owners would race. (b) Pure Dart crypto → unaudited, rejected.

**Consequences.** + one implementation of all security-critical and sync logic, fuzzable and property-testable with `cargo test`. − Adds Rust to the toolchain and to hiring; FFI boundary design and binary size (expect +5–10 MB per ABI) must be managed; debugging spans two languages. If S-1/S-2 fail, fall back to option (a) with generic notifications.

---

## ADR-004: MLS (RFC 9420) via OpenMLS as the E2EE protocol

**Status:** Proposed — requires review by an external cryptographer before Phase 2 implementation starts (see OD-01).

**Context.** Requirements: forward secrecy, post-compromise security, secure groups, multi-device with device-specific keys, device revocation, no proprietary crypto. Two established families exist.

| Criterion | Signal Protocol (libsignal) | MLS (RFC 9420, OpenMLS) |
|---|---|---|
| Standardisation | De-facto standard, extensive academic analysis; PQXDH and (2025) SPQR "triple ratchet" post-quantum additions | IETF standard RFC 9420 (2023); formal analyses during standardisation |
| Track record | Billions of users (Signal, WhatsApp variants) | Growing: Webex, Wire, RCS Universal Profile adoption, Matrix work |
| 1:1 messaging | Excellent: per-message ratchet, mature async model | Works (2-member group); FS granularity per epoch/secret-tree |
| Groups | Sender Keys: weak post-compromise security, O(n) pairwise fan-out for membership change | Native: TreeKEM, O(log n) updates, strong PCS |
| Multi-device | Each device pair is a session; group ops fan out per device; clients must manage device lists | Each device is a leaf; uniform model for 1:1, groups and multi-device |
| Licence | **AGPL-3.0** (signalapp/libsignal). Using it in a distributed app imposes AGPL obligations on the client; there is no official Dart binding | **MIT** (OpenMLS) |
| Server role | Simple mailbox | Delivery Service must **order handshake messages per group** (we already need ordering — ADR-008) |
| Post-quantum | Deployed (PQXDH + SPQR) | PQ/hybrid ciphersuites in IETF drafts; not yet standard |
| Recent security events | Mature | OpenMLS: Feb-2026 advisory GHSA-8x3w-qj7j-gqhf (tag validation, broke PCS; fixed ≥ 0.7.2) and a 2026 SRLabs audit funded by the Sovereign Tech Agency (fixes released) — shows active maintenance *and* that it is younger code |

**Decision (proposed).** Use **MLS via OpenMLS** for *all* end-to-end encrypted conversations (1:1, groups, private community channels) and as the key source for call encryption and story-key distribution. Ciphersuite: `MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519` (mandatory-to-implement) at launch; adopt a hybrid PQ ciphersuite once standardised and available in OpenMLS (tracked in OD-01).

**Reasoning.** One protocol for every communication model and for multi-device, permissive licence, better group security. The main costs are: younger implementation, no deployed PQ protection yet ("harvest now, decrypt later" risk for long-lived secrets), and a server that must sequence commits.

**Consequences.** Server implements an MLS-aware Delivery Service (commit ordering, KeyPackage directory, Welcome routing) without access to content. We pin OpenMLS versions, subscribe to its advisories, and run RFC 9420 test vectors in CI. **If the external review recommends libsignal for 1:1**, the licence consequence (AGPL client or a negotiated licence) is a business decision for the product owner.

---

## ADR-005: Go modular monolith backend

**Status:** Accepted

**Decision.** A single Go binary (`pingod`) with internal modules: `identity`, `devices`, `keys` (MLS KeyPackages), `conversations`, `delivery`, `realtime`, `media`, `stories`, `communities`, `calls`, `notifications`, `moderation`, `admin`, `platform` (config, db, observability). Modules communicate through Go interfaces and in-process domain events; no module reads another's tables directly (enforced by package layout and a lint rule).

**Why Go.** Excellent for high-connection-count network services (goroutines, low memory per WebSocket), simple deployment (static binary), strong standard library (`net/http` routing since 1.22), mature PostgreSQL driver (`pgx`), and LiveKit (ADR-011) is itself Go. Disadvantage: less expressive type system than Rust/Kotlin; we compensate with code-generated SQL (`sqlc`) and Protobuf types.

**Library baseline (minimal):** `net/http` (stdlib routing), `pgx/v5`, `sqlc`, `goose` (migrations), `riverqueue/river` (jobs, ADR-006), `coder/websocket`, `google.golang.org/protobuf`, `go-redis/v9`, OpenTelemetry SDK, `aws-sdk-go-v2/s3` (S3-compatible), `golang.org/x/crypto/argon2`. Each further dependency needs justification in the PR.

**Consequences.** Horizontal scaling by running N identical instances behind a WebSocket-capable load balancer; cross-instance real-time fan-out via Redis pub/sub (ADR-006). Extraction of a module into a service is permitted only under ADR-020's criteria.

---

## ADR-006: PostgreSQL as system of record; Postgres-backed job queue; Redis for ephemeral state only

**Status:** Accepted (modifies the proposed "Redis for background processing")

**Context.** Message acceptance writes a row and must enqueue push-notification and fan-out work. With a Redis queue, the DB commit and the enqueue are two systems: a crash between them loses or duplicates work (dual-write problem). Redis persistence (RDB/AOF) is also weaker than PostgreSQL's.

**Decision.**
- **PostgreSQL 16+** is the only durable store of record.
- **Background jobs** use **River** (Postgres-backed queue for Go), so jobs are enqueued *in the same transaction* as the data change (transactional outbox semantics).
- **Redis** is used only for data that may be lost without harm: presence, typing indicators, rate-limit counters, short-lived caches, and **pub/sub for cross-instance WebSocket wake-ups**. Correctness never depends on a pub/sub message arriving (clients always catch up from Postgres by sequence number — see OFFLINE_SYNC).

**Consequences.** + Exactly-once enqueue, one fewer durable system. − Job throughput bounded by Postgres; acceptable at expected scale (River benchmarks in the thousands of jobs/s); revisit with a dedicated broker (NATS JetStream) only on measured need.

---

## ADR-007: REST/JSON for operations, WebSocket + Protobuf for real-time

**Status:** Accepted

**Decision.**
- REST (`/v1/...`, JSON, RFC 9457 problem details) for account, profile, device, community admin, media upload negotiation, history paging.
- One authenticated WebSocket per foreground device for real-time: message submit/ack, new-message notifications, receipts, typing, presence, call signalling. Frames are **Protobuf** (binary ciphertext without base64 overhead; strict cross-language schema in `proto/`).
- The same Protobuf message types are used inside REST for ciphertext-bearing payloads where useful (`application/x-protobuf`) — JSON with base64url otherwise.

**Rejected:** gRPC to mobile (weaker mobile tooling, proxies), GraphQL (no benefit for this domain, harder to cache/rate-limit), MQTT (extra broker).

---

## ADR-008: Server-assigned per-conversation sequence numbers; client-generated UUIDv7 IDs

**Status:** Accepted

**Decision.** Every message has a **client-generated UUIDv7** `client_msg_id` (idempotency key, unique per sender device) and, once accepted, a **server-assigned, gap-free per-conversation `seq`** (`bigint`). `seq` defines canonical order for all devices and the MLS commit order. Clients never order by wall-clock time across senders.

**Consequences.** One serialisation point per conversation (row lock on `conversations.next_seq`) — fine for chat-sized conversations; hot public community channels may require a separate sequencing strategy (tracked in RISK R-12). Full details in [OFFLINE_SYNC](OFFLINE_SYNC.md).

---

## ADR-009: SQLCipher encrypted local database, keys in platform keystores

**Status:** Accepted

**Decision.** The local DB is SQLite with **SQLCipher** (AES-256, page-level), opened by the Rust core. The 256-bit DB key is random, generated on first run, and wrapped by a key held in **iOS Keychain** (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, shared with NSE via an App Group keychain access group) / **Android Keystore** (hardware-backed where available, StrongBox if present). Local media files are stored encrypted with per-file keys recorded in the DB. FTS5 indexes live inside the encrypted DB.

**Consequences.** ~5–15% DB overhead; key must be available to the NSE while the device is locked after first unlock (trade-off documented in SECURITY_ARCHITECTURE).

---

## ADR-010: Client-side encrypted media in S3-compatible storage

**Status:** Accepted

**Decision.** Sender encrypts each attachment with a fresh random key (AES-256-GCM in fixed-size chunks with per-chunk nonces and a final-chunk flag, enabling streaming and range download), uploads ciphertext via **pre-signed URL** to S3-compatible storage, and sends `{object_id, key, sha256(ciphertext), size, mime, thumbnail(encrypted)}` inside the E2EE message. The server sees only object size and timing. Objects are referenced by random IDs; lifecycle rules delete them after the retention window (OD-10).

**Consequences.** No server-side transcoding or thumbnailing for private media (all on-device). Provider portability (AWS S3, Cloudflare R2, Backblaze B2, MinIO for dev).

---

## ADR-011: WebRTC with self-hosted LiveKit SFU; MLS-derived frame encryption

**Status:** Proposed — Spike **S-5** (Flutter LiveKit client with custom key provider, CallKit integration, E2EE overhead on low-end Android).

**Context.** Group calls need an SFU (mesh does not scale past ~4 participants on mobile uplinks). Options: LiveKit (Go/Pion, Apache-2.0, Flutter SDK with E2EE support), Janus (C, GPL-3.0), mediasoup (Node/C++, ISC, no first-party Flutter SDK), Jitsi (Java, heavy).

**Decision (proposed).** Self-host **LiveKit** for group calls. Media is end-to-end encrypted with insertable-streams frame encryption; the frame key is derived from the conversation's MLS group via the MLS **exporter** (`MLS-Exporter("pingo call", call_id, 32)`), rotated when membership changes. Signalling (offer/ringing/accept) travels over Pingo's own authenticated channel; LiveKit access tokens are minted by the `calls` module.

**Open:** 1:1 calls via P2P WebRTC + TURN (cheaper bandwidth, more code paths) vs. LiveKit for everything (one path) — **OD-04**.

**Consequences.** Operate LiveKit nodes (UDP port ranges, TURN/TLS fallback), bandwidth is the main cost driver. SFU sees participant IPs, timing and packet sizes but not media content.

---

## ADR-012: Public community channels and public stories are not E2EE

**Status:** Proposed — needs product-owner sign-off (resolves contradiction C-1/C-2).

**Context.** E2EE protects content from the server; it provides no confidentiality when *anyone* may join and read. MLS groups of tens of thousands of devices are also operationally impractical, and public spaces need server-side moderation, spam control and new-member history.

**Decision.** Content in **public** community channels and **Public**-audience stories is stored server-readable (TLS in transit, encrypted at rest by storage), in **separate tables** from E2EE content so that private-message tables can never hold plaintext. Private communities use MLS up to a cap (OD-05). The UI shows an explicit "Not end-to-end encrypted — visible to anyone who joins" label.

**Consequences.** "E2EE by default" holds for all *private* communication; public spaces are honestly labelled. Enables server moderation where it matters most.

---

## ADR-013: Content-free push notifications

**Status:** Accepted

**Decision.** FCM and APNs payloads contain no message content, sender or conversation identifiers — only an opaque wake-up token (`{v:1, t:"msg"}`) with collapse key. iOS: `mutable-content` alert push processed by the NSE, which fetches and decrypts via the Rust core and renders a local notification; VoIP pushes (PushKit) only for incoming calls. Android: high-priority data message → background fetch/decrypt → local notification. If decryption fails within the extension time budget, show a generic "New message".

**Consequences.** Google/Apple learn only that the device received *some* Pingo event at a time. Requires ADR-003 for the iOS NSE path.

---

## ADR-014: Username-only identity with account signing key and recovery key

**Status:** Proposed — depends on OD-02. **Amended by [ADR-023](#adr-023-verified-private-phone-number-plus-unique-username):** registration now also requires a verified, private phone number. The account signing key and recovery key design below is unchanged.

**Decision.**
- Each account has an **Account Signing Key (ASK, Ed25519)** generated on the first device. The ASK signs the account's **device list** (device ID + MLS signature public key). Other clients only accept a device into a conversation if it appears in a device list signed by the account's ASK (cross-signing; defends against server-injected "ghost devices").
- The ASK private key is held by all the user's devices (transferred during linking) and backed up **encrypted under the recovery key** on the server (server stores only ciphertext).
- **Recovery key**: 128-bit random, shown once as a 24-word-style human encoding (exact encoding chosen in Phase 1); used to (a) prove account ownership for recovery and (b) decrypt the ASK backup.
- Losing all devices and the recovery key ⇒ account cannot be recovered (unless OD-02 email recovery is adopted, which recovers the *username* and creates a new ASK, visibly resetting trust).

---

## ADR-015: Password authentication with Argon2id, device keys and opaque revocable tokens

**Status:** Accepted (OPAQUE PAKE re-evaluated in Phase 6)

**Decision.**
- Registration/login with username + password. Server stores **Argon2id** hash (memory ≥ 64 MiB, t=3, p=1, tuned on production hardware) with per-user salt and a server-side pepper held in a secrets manager.
- Each device registers a **device authentication key** (Ed25519, generated in the core, private part wrapped by keystore). Token refresh requires a signature over a server challenge with this key, binding sessions to the device.
- **Access tokens**: opaque 256-bit random, 15-minute TTL, stored hashed (SHA-256) with Redis cache in front of Postgres. **Refresh tokens**: opaque, rotating, single-use, 90-day sliding expiry, family revocation on reuse detection. JWTs rejected because immediate revocation (FR-ID-09) is a hard requirement.
- Rate limiting and progressive delays per username and per IP; optional proof-of-work/attestation on registration (see SECURITY_ARCHITECTURE § Abuse).

**Alternatives.** OPAQUE (server never sees password; `opaque-ke` crate) is stronger but adds protocol complexity; passkeys are attractive but do not fit "username-only" recovery on all devices yet. Both are candidates for later.

---

## ADR-016: No follow graph; connections are accepted conversations

**Status:** Accepted (product requirement)

**Decision.** No follower/following entities, counts or rankings exist in the data model. A *connection* is derived from an accepted 1:1 conversation. Story default audience = connections. Community member counts are shown as plain numbers only.

---

## ADR-017: Message search is on-device only

**Status:** Accepted

**Decision.** SQLite FTS5 index inside the encrypted local DB, maintained by the core on insert/edit/delete. No server-side search of E2EE content. Public community channels MAY gain server-side search later (they are server-readable under ADR-012).

---

## ADR-018: Restricted-audience stories use a per-story key fanned out over 1:1 E2EE channels

**Status:** Proposed

**Decision.** Each story item is encrypted with a fresh random key (as ADR-010 media). The key is distributed as a small control message over the author's existing **1:1 MLS conversations** with each audience member (connections are by definition people with a 1:1 conversation). Recipients cannot see who else is in the audience (unlike a shared MLS "audience group", which would leak membership to members). The server holds the encrypted story blob and an **audience ACL** (account IDs) for access control and deletion; the server therefore knows the audience list (documented metadata exposure). Public stories follow ADR-012.

**Consequences.** Posting to N connections costs N small sends (≈ 200–300 bytes each) — acceptable up to a few thousand connections; batch submission API minimises round trips.

---

## ADR-019: Encrypt at send time, not at compose time

**Status:** Accepted

**Decision.** Messages composed offline are stored as plaintext **only inside the encrypted local DB** and are MLS-encrypted immediately before transmission, after the client has caught up to the conversation's latest epoch. This avoids messages encrypted for stale epochs (which other members may already have deleted keys for) and avoids leaking messages to members removed while the sender was offline.

---

## ADR-020: No microservices before evidence

**Status:** Accepted

**Decision.** Stay a modular monolith. A module may be extracted into a separate deployable only when **at least one** holds and is measured: (a) independent scaling need with ≥ 3× resource-profile difference (e.g. SFU — already separate as LiveKit; media processing for public content), (b) different availability/security boundary (e.g. Trust & Safety tooling with restricted staff access), (c) team ownership friction with > ~3 teams. Extraction requires a new ADR.

---

## ADR-021: Interim implementation choices for the first functional build (pre-E2EE)

**Status:** Accepted (interim — each item below names what replaces it)

**Context.** The first functional build (identity, profiles, search, 1:1 real-time messaging) was implemented before validation spikes S-1…S-6 and before any E2EE work. Several documented designs depend on those spikes. Rather than block, the build makes these explicit, reversible choices. Each is a deviation from the target design, not a change to it.

| # | Interim choice | Target design | Replaced when |
|---|---|---|---|
| 1 | Message payloads are UTF-8 JSON (`{"v":1,"type":"text","text":…}`) sent with `envelope = 'plain-v0'`. **The server can read them. This is NOT end-to-end encryption**, and the app shows a warning banner in every chat. | `mls-v1` MLS ciphertext (ADR-004) | Phase 5 E2EE, after external review. `plain-v0` is then rejected by the server for new messages. |
| 2 | The server is the message history store (no `expires_at` enforcement). | Server stores ciphertext for delivery only, with expiry (DATABASE_DESIGN) | Together with 1 |
| 3 | Dart networking/state in the Flutter app. Pending sends live in memory only. | Rust core with SQLCipher outbox (ADR-002/003) | Spike S-1, then offline queue (Phase 5) |
| 4 | JSON WebSocket frames. Events are hints; clients resync by `seq` over REST. | Protobuf frames | When the Rust core and `proto/` land |
| 5 | `ChangeNotifier` controllers plus an `InheritedWidget` scope; no Riverpod/go_router. | Riverpod + go_router (CLAUDE.md) | Revisit when navigation/state complexity justifies the dependency |
| 6 | Messages and conversations live in one Go module (`conversations`). | Separate `messaging` module | When groups/MLS commits add enough surface to split |
| 7 | Account key, recovery key and device-key-bound refresh columns are nullable and unused. Recovery is not offered; the UI says so. | Recovery key + device-bound tokens (SECURITY_ARCHITECTURE) | Phase 5 |
| 8 | Real-time hub and rate limiter are in-process, so the server is single-instance only. | Redis-backed fan-out and limits | Before running more than one API instance |
| 9 | A web build of the Flutter app exists **for automated browser end-to-end tests only**. | Android/iOS are the product targets | — (kept as a test harness) |

**Consequences.** Anything described as "E2EE" in other documents is **not implemented**. Do not describe the current build as private or encrypted. Push notifications are not implemented, so no message content can leak through them. Server logs contain route patterns, status codes and timings only; an integration test checks that a sent message body never appears in the logs.

---

## ADR-022: Phase 3 messaging features on the interim plain-v0 build

**Status:** Accepted (interim — extends ADR-021; every item is replaced or re-checked when MLS lands)

**Context.** Phase 3 adds groups, replies, reactions, edit/delete, typing, read receipts, photos, documents, voice notes and in-conversation search while messages are still `plain-v0` (server-readable, **not** E2EE). Some of these features are designed in the target architecture as encrypted MLS application messages. Shipping them now requires choices that only make sense while the server can read content.

| # | Choice | Why | Target / replaced when |
|---|---|---|---|
| 1 | The server parses `plain-v0` payloads (`{"v":1,"type":"text\|image\|file\|voice","text":…}`) to validate type, length and attachment linkage, and stores a `search_text` copy. | Validation and search need it while content is server-readable anyway. | MLS: payloads become opaque; the column is dropped. |
| 2 | Search runs server-side, inside **one** conversation the caller can read, using escaped `ILIKE`. Query strings travel in a POST body (never URLs) and are never logged. | Simple, correct access control; no new search infrastructure. | On-device search over the local store (ADR-017). |
| 3 | Edits, deletes, reactions and read receipts are **server-side state** (REST + WS events), not MLS messages. Every change bumps a per-conversation `rev`, and clients catch up with `changed_after_rev`. | Gives reliable real-time sync and reconnect catch-up with the current seq/rev model. | MLS application messages (API_SPECIFICATION §9). |
| 4 | Delete = "delete for everyone": the payload, `search_text`, reactions and attachment blob are wiped. A `message_audit` row (action, actor, sender, time — **no content**) is kept. Group admins/owners can delete others' messages (moderation). There is no "delete for me". | The deletion must remove content; the audit lets admins and support see that something happened. | Unchanged in principle; with MLS the server can only tombstone ciphertext. |
| 5 | Edits are allowed for the sender only, within 24 h, and must keep the content type. The old text is not retained. | Matches common expectation and avoids version history of private text. | Same rule, enforced by clients under MLS. |
| 6 | Group history is visible from the time of joining (`joined_seq`), including reply previews. Invitations use membership state `requested`; invitees send no read receipts. | Least-surprise privacy for existing members; matches MLS, where new members cannot decrypt old epochs. | Same. |
| 7 | Roles: owner (one; cannot be removed; leaving transfers ownership), admin, member. All checks are server-side. | Minimal model that covers moderation. | Community roles (Phase 4) are separate. |
| 8 | Attachments are stored on the local filesystem (`PINGO_MEDIA_DIR`, 0700/0600, random keys, atomic writes) — never in PostgreSQL. Images are decoded and **re-encoded** (EXIF/GPS stripped, orientation applied, pixel limits), documents are allowlisted by content sniffing (PDF, macro-free OOXML, UTF-8 text), audio by container. Downloads require authentication and membership; there are no public or presigned URLs. Unsent uploads are deleted after 24 h. | No new infrastructure; safe defaults; single-instance like the hub (ADR-021 #8). | S3-compatible storage with client-side encryption (§6 of API spec) before multi-instance or E2EE. |
| 9 | Attachment metadata (type, size, dimensions, duration, filename) is server-visible. Voice-note duration is reported by the client and only range-checked. | Required by item 8. | Moves inside 🔒 message content with E2EE media. |
| 10 | Typing is an ephemeral WS frame; the hub checks membership, rate-limits to 1/s per conversation, sends "stop" on disconnect, and never stores it. Clients expire indicators after 6 s. | Matches the target design (§9), already. | Unchanged. |

**Consequences.** The server can read message text, captions, filenames and attachments. The in-app "not end-to-end encrypted yet" warning remains in every chat. No push notifications exist, so nothing leaks through them. A single API instance is still required (hub, rate limiter and blob store are local).

---

## ADR-023: Verified private phone number plus unique username

**Status:** Accepted in principle (product brief, 2026-12-04). Sub-decisions open: OD-19 (OTP provider, countries, budget), OD-20 (contact discovery), OD-25 (migration of existing accounts).

**Context.** The Phase 0 design was username-only (ADR-014, FR-ID-01), and R-05 rated cheap bot registration as a top risk. The product brief now requires a verified phone number at registration as an anti-spam measure, while keeping phone numbers private and usernames as the only way to find people. A phone number is not proof of a human: SMS farms, virtual numbers and SIM-swap attacks are common, and OTP traffic is a target for SMS-pumping (toll) fraud.

**Decision.**
1. **Registration = verified phone + unique username + password** (Argon2id, ADR-015). The password stays: the phone number is never a password substitute and never sufficient alone to take over an existing account.
2. **Phone numbers are private.** Stored as (a) `phone_lookup = HMAC-SHA256(k_phone, E.164)` with `k_phone` in the secrets manager/KMS, for uniqueness and lookup (a plain hash is brute-forceable over the small number space), and (b) `phone_ct`, the E.164 number envelope-encrypted with a KMS key, used only to send OTPs and security notices. No API returns another user's number; the owner sees it masked (`+27 •• ••• 4567`). Logs never contain numbers (only the HMAC prefix).
3. **Discovery stays username-only.** No address-book upload or "find friends by number" (OD-20, recommended: never, or only with a reviewed private contact-discovery design).
4. **OTP:** 6 digits, 5-minute TTL, stored as a hash, max 5 verification attempts per code, max 3 sends per number per hour and 10 per day with escalating resend delays, SMS with optional voice fallback. Codes are bound to the device that requested them.
5. **Bot and fraud defence in layers** (OTP alone is not enough): app attestation (Play Integrity / App Attest) with proof-of-work fallback; rate limits per number, prefix, IP, ASN and device; a country allow-list and per-country/prefix velocity caps against SMS pumping; provider fraud-guard features; daily OTP spend alarms; risk scoring of registrations (velocity, attestation verdict, number type such as VoIP); stricter limits for new accounts (message requests per day, group invites); account reporting and blocking.
6. **Phone-number change** from a signed-in device: password re-check → OTP to the new number → security notice to the old number and all devices → old number released after 30 days. Without a signed-in device, the change goes through account recovery (SECURITY_ARCHITECTURE §8).
7. **Recycled numbers.** When a verified number is registered by someone new, the earlier account loses the number (it must verify a new one at next sign-in) but keeps its data; the new owner never gains access to it.
8. **Recovery and E2EE.** Phone OTP can recover the *account and username* only together with the recovery key, or after a 7-day waiting period with notices to all existing devices; in the latter case a **new account signing key** is created, contacts see a safety-number change, and no message history is restored (ADR-014, OD-02, OD-03).

**Consequences.** Adds a paid external dependency (SMS/OTP provider) and personal data under POPIA/GDPR (phone numbers). Raises the cost of mass registration but does not eliminate it. Reverses the Phase 0 differentiator "no mandatory phone number" (PRD §1.1 updated). Existing interim accounts need a migration path (OD-25).

---

## ADR-024: Media quality pipeline: originals, delivery copies and adaptive playback

**Status:** Proposed — validate with spike **S-7** (on-device transcoding quality/speed on low-end Android and older iPhone, using real images and videos).

**Context.** Media quality is a top product priority. Private media is end-to-end encrypted (ADR-010), so the server cannot transcode or thumbnail it. Public media (public community channels, public stories, ADR-012) can be processed server-side. The interim Phase 3 build re-encodes images on the server (ADR-022 #8), which does not preserve originals; that is replaced by this ADR.

**Decision.**
1. **Two explicit quality modes, chosen per send:** **HD** (default) and **Original**. A third, **Data saver**, applies only to auto-download and to sends on metered connections when the user enables it. Original mode uploads the user's file unchanged except for location/metadata stripping (OD-22); the receiver can always download the original.
2. **Originals and delivery copies are distinct objects.** Each media item has one optional `original` variant and one or more `delivery` variants plus a `thumbnail` (and an inline blurhash). Each variant is a separate encrypted object with its own key and digest, all listed in the (encrypted) message content.
3. **Private (E2EE) media is processed on the sender's device** with the platform's hardware codecs (MediaCodec / AVFoundation); no FFmpeg in the app binary (licence and size, CLAUDE.md). Images: decode with orientation applied; HD = long edge ≤ 4096 px at high quality (JPEG q≈90 or HEIC where the receiver supports it); keep the source untouched when it is already within the HD limits and size budget. Videos: H.264 High profile (HEVC when both sides support it); HD rendition up to 1080p at ~8 Mbps (30 fps) or ~12 Mbps (60 fps), plus a 480p ~1.2 Mbps rendition for poor networks; source rotation and aspect ratio preserved.
4. **Adaptive playback.** Videos are fragmented MP4 (CMAF) with chunked AES-GCM encryption (ADR-010) so they can be streamed with range requests; the player picks the rendition by measured bandwidth and can switch at fragment boundaries. Public videos use a server-side HLS/CMAF ladder (240p–1080p, plus original) produced by an FFmpeg worker (server only).
5. **Uploads are resumable**: multipart with pre-signed parts; upload state persisted in the core so uploads survive app restarts; per-part retry with backoff; progress shown per item. The message is sent only after all required variants are uploaded (delivery copy + thumbnail first; original may follow).
6. **Storage and delivery:** S3-compatible storage behind a CDN. Encrypted objects are cacheable (ciphertext) and fetched with short-lived signed URLs; public renditions are cached at the edge. Originals are retained for the retention window (OD-10) like other media; storage cost is evaluated against user experience, not minimised blindly (OD-22).
7. **Measurable acceptance criteria** (automated in the media test suite; see TESTING_STRATEGY §11):
   - Original mode: decoded pixels / video elementary streams identical to the source (hash match after metadata stripping).
   - HD image: SSIMULACRA2 ≥ 80 against the source resized to the same dimensions; no visible banding on gradient test images; exact aspect ratio (±1 px) and EXIF orientation applied.
   - HD video: VMAF ≥ 93 (1080p model) against the source scaled to the rendition size; 480p rendition VMAF ≥ 80; A/V sync drift ≤ 40 ms; rotation preserved.
   - Speed (reference mid-range Android, 4G profile 10/3 Mbps, 50 ms RTT): thumbnail/blurhash shown with the message (< 100 ms); HD photo fully loaded p75 ≤ 1.5 s; video first frame p75 ≤ 1.0 s; rebuffering ≤ 1% of playback time; 1-minute 1080p video prepared on-device in ≤ 1× real time.
   - Reliability: an upload interrupted 3 times (network loss, app kill, reboot) completes without restarting from zero and without duplicating the message.

**Consequences.** Heavier client work (transcoding, multiple uploads) and higher storage/bandwidth cost per item; better perceived quality and control. Server sees only object sizes and counts for private media (variant count reveals "this is a video"). Requires spike S-7 and real-device testing on several network profiles.

---

## ADR-025: Chat personalisation is private, synced user data with enforced readability

**Status:** Proposed

**Decision.**
1. **Appearance settings are personal** (only the user sees their wallpaper and conversation theme; nothing is shared with other participants).
2. **Global app theme** (system/light/dark) and **per-conversation themes** are independent. A conversation theme defines both a light and a dark variant (bubble colours, accent, chat background, wallpaper), so it follows the global appearance.
3. **Readability is enforced, not advised:** bubble text colour is computed to reach ≥ 4.5:1 contrast against the bubble; user-chosen colours are restricted to a vetted palette or validated before saving; wallpapers get an automatic dimming/blur scrim so date separators, system messages and bubble edges stay ≥ 4.5:1 / ≥ 3:1; "reduce transparency" and high-contrast settings override decorative choices.
4. **Wallpaper library:** solid colours, subtle gradients and minimal patterns are generated on device (vector, no download); nature, abstract, light and dark photographs are downloaded on demand from Pingo's CDN, only from properly licensed sources (OD-24).
5. **Custom wallpapers:** picked from the device, previewed with pan/zoom crop before applying, stored as encrypted media (ADR-010) and referenced from the settings.
6. **Sync:** settings and custom wallpapers sync across the user's devices through the user's encrypted self-conversation once E2EE ships (Phase 5); until then they are stored on the device only. "Reset to default" per conversation and globally.

---

## ADR-026: Phase 4 and Phase 5 sequencing around E2EE

**Status:** Proposed — needs product-owner approval (**OD-23**).

**Context.** Phases 1–3 were built on the interim `plain-v0` envelope (ADR-021, ADR-022). Phase 4 (stories, communities, media quality) depends on E2EE in its target design: restricted stories use per-story keys fanned out over 1:1 MLS conversations (ADR-018), private media is encrypted on device (ADR-010, ADR-024), and private communities are MLS groups (OD-05). E2EE itself is scheduled for Phase 5.

**Options.** (A) Strict order: build Phase 4 on `plain-v0`, then E2EE in Phase 5 — fastest visible features, but private stories, private communities and the media pipeline are built twice, and more private content is server-readable for longer. (B) E2EE first — least rework, but delays social features by months. (C) **Parallel workstreams (recommended):** keep Phase 4 and Phase 5 as separate deliverables with separate acceptance, but start the Phase 5 foundation (Rust core spikes S-1/S-2, MLS 1:1, durable outbox, external cryptographer engagement) at the same time as Phase 4. In Phase 4, build public content (public communities, public stories) in its final non-E2EE form (ADR-012, no rework), and build private stories/media/private communities behind the envelope abstraction with the existing "not end-to-end encrypted yet" labelling, switching to E2EE when Phase 5 lands.

**Consequences of (C).** Needs at least one engineer dedicated to the Phase 5 foundation during Phase 4; avoids a second rewrite of the media pipeline (S-7 designs client-side processing from the start); public/private boundaries are explicit in the data model from day one.

---

## Open decisions

These are unresolved and **must not be silently assumed** in implementation. Each has an owner and a deadline phase.

| ID | Decision | Options | Recommendation | Needed by |
|---|---|---|---|---|
| OD-01 | Final E2EE protocol confirmation & PQ plan | MLS everywhere (ADR-004) / libsignal 1:1 + MLS groups | MLS everywhere; external cryptographer to review; adopt hybrid PQ MLS ciphersuite when standardised | Before Phase 2 |
| OD-02 | Account recovery channels | Recovery key / + verified phone (now mandatory, ADR-023) / + optional email / social recovery | Recovery key restores account and keys; verified phone + 7-day wait recovers the account with **new** keys and a visible trust reset; no email | Before Phase 5 recovery work |
| OD-03 | Encrypted message backup | None (device transfer only) / encrypted cloud backup under recovery key / under PIN with HSM-enforced guess limits | None at beta; recovery-key-encrypted backup in v1.x; PIN+HSM only with audited design | Phase 2 design review |
| OD-04 | 1:1 call topology | P2P + TURN / SFU for all | SFU for all initially (one code path), measure cost, add P2P later | Before Phase 5 |
| OD-05 | Private community E2EE size cap & behaviour beyond | Hard cap (e.g. 1,000 members) / switch to non-E2EE with consent | Hard cap 1,000 at launch; larger private communities require owner to opt into non-E2EE with member notice | Before Phase 4 |
| OD-06 | Verifiable abuse reports (message franking) | None / MLS-compatible franking scheme | Research in Phase 2, decide before Phase 4 | Phase 4 |
| OD-07 | Key transparency | None (manual safety numbers) / KT log | Safety numbers at launch; KT design in v1.x | v1.x |
| OD-08 | Hosting provider, regions, launch jurisdictions, data residency | — | Product/legal decision; affects POPIA/GDPR/other obligations | Before Phase 1 infra |
| OD-09 | Minimum age and child-safety policy | 13+ / 16+ / 18+ | Legal input required; affects onboarding and community features | Before beta |
| OD-10 | Retention windows | Undelivered ciphertext, media, call metadata, logs | 30 d undelivered messages, 30 d media after upload, 90 d call metadata, 30 d logs | Phase 2 |
| OD-11 | Read-receipt / typing / last-seen defaults | On / off | On, reciprocal, user-controllable | Phase 2 |
| OD-12 | Brand font, final colour palette, logo | — | See UI_DESIGN_SYSTEM proposals; needs brand designer | Phase 1 |
| OD-13 | Desktop/web clients | None / desktop later / web | Desktop later via Rust core; web deferred (key storage in browsers is weak) | v1.x |
| OD-14 | Story viewer privacy | Viewers always visible to author / viewers may hide | Always visible to author (expected behaviour); revisit after beta | Phase 3 |
| OD-15 | Rust core owns DB (ADR-003) | Rust owns DB / Dart owns DB | Rust owns, pending S-1/S-2 | Before Phase 2 |
| OD-16 | Username change policy | Free / cooldown / paid | Once per 30 days; old name held 30 days | Phase 1 |
| OD-17 | Max group size | 256 / 1,024 | 256 at MVP; raise after commit-cost tests | Phase 2 |
| OD-18 | Business model | — | Affects infra budget (calls, media). Product decision | Before Phase 5 |
| OD-19 | SMS/OTP provider, supported countries, voice fallback, monthly budget | Twilio Verify / Vonage Verify / MessageBird / regional aggregator | Provider with built-in SMS-pumping fraud guard; launch-country allow-list; spend alarms. **Purchase — needs approval** | Before Phase 5 identity work |
| OD-20 | Contact discovery by phone number | Never / opt-in address-book matching with private contact discovery | Never at launch: usernames only; revisit only with a reviewed private-discovery design | Phase 5 |
| OD-21 | Meaning of "contacts" for status audiences | Connections (accepted conversations, ADR-016) / device address book via phone matching | Connections; "selected" = chosen connections, "except" = connections minus chosen | Before Phase 4 stories |
| OD-22 | Original-quality media: metadata and storage | Keep all metadata / strip location by default / strip all; retention of originals | Strip location and device identifiers by default (toggle per send); keep originals for the normal media retention window; review storage cost after beta | Before Phase 4 media |
| OD-23 | Phase 4/5 sequencing around E2EE (ADR-026) | Strict order / E2EE first / parallel workstreams | Parallel workstreams | **Now** (blocks Phase 4 planning) |
| OD-24 | Wallpaper photography source | Commission / licensed stock / CC0 libraries | Commission or licensed stock with written licence; no scraped images. May need purchase approval | Phase 5 |
| OD-25 | Existing interim accounts without a phone number | Force verification at next sign-in / grace period / reset dev data | Pre-launch data is test data: verify at next sign-in; no production users exist yet | Phase 5 identity work |

---

## Contradictions identified in the original brief (and their resolution)

| ID | Tension | Resolution |
|---|---|---|
| C-1 | "E2EE by default" vs public, discoverable, moderated communities | ADR-012: public channels labelled non-E2EE; private communities E2EE (OD-05) |
| C-2 | "Stories visible to everyone" vs E2EE | ADR-012 + ADR-018: Public stories non-E2EE; restricted stories E2EE |
| C-3 | "Message search" vs E2EE | ADR-017: on-device only |
| C-4 | "History synchronisation" vs no server plaintext + forward secrecy | Device-to-device history transfer at linking; server holds only undelivered ciphertext; backups via OD-03 |
| C-5 | "Secure account recovery" vs username-only, no phone | ADR-014 recovery key (+ OD-02). Messages are *not* recoverable without backup — must be explained to users |
| C-14 | Phase 5 brief: mandatory verified phone vs Phase 0 "no phone number" differentiator and username-only discovery | ADR-023: phone required but private and never searchable; discovery by username only |
| C-15 | "Original quality, server transcoding, adaptive bitrate" vs E2EE private media (server cannot read it) | ADR-024: on-device processing and encrypted renditions for private media; server-side HLS only for public media |
| C-16 | "Status: contacts" vs no phone contacts / no follow graph | OD-21: contacts = connections |
| C-17 | Phase 4 social features vs E2EE arriving in Phase 5 | ADR-026 / OD-23: parallel workstreams |
| C-6 | Redis for background processing vs zero message loss | ADR-006: Postgres-backed jobs |
| C-7 | Offline as differentiator vs physical limits | PRD §6: compose/queue offline; no delivery without a network path |
| C-8 | Edit/delete vs E2EE | Edits/deletes are authenticated requests honoured by compliant clients; no erasure guarantee |
| C-9 | Moderation vs E2EE in private groups/communities | User reports + metadata signals; OD-06 franking |
| C-10 | "Shared codebase" vs required native code | ADR-002: native escape hatches planned and budgeted |
| C-11 | Glass aesthetics vs performance/accessibility | UI_DESIGN_SYSTEM §5 budgets; reduced-transparency fallback |
| C-12 | Public stories vs no discovery/engagement system | FR-STO-08: reachable only via profile; no feed |
| C-13 | Typing indicators/receipts vs metadata minimisation | Privacy settings; receipts sent E2EE; typing ephemeral, never stored |

---

## ADR template

```
## ADR-NNN: Title
**Status:** Proposed | Accepted | Needs validation | Superseded by ADR-MMM  · **Date:** YYYY-MM-DD
**Context.** What forces are at play; evidence; constraints.
**Options considered.** With honest pros/cons.
**Decision.** What we will do.
**Consequences.** Positive, negative, follow-up work, what would make us revisit.
```
