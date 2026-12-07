# Pingo — System Architecture

| | |
|---|---|
| Status | Phase 0 baseline — v0.1 |
| Decisions | [ARCHITECTURAL_DECISIONS.md](ARCHITECTURAL_DECISIONS.md) (ADR-nnn references below) |

> **Verification status.** Nothing in this document is implemented yet. Component choices marked *Needs validation* depend on spikes S-1…S-6 listed in [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md#phase-1-pre-work-validation-spikes).

---

## 1. Architectural principles

1. **The server is an untrusted courier for private content.** It routes, orders and stores ciphertext; it never needs plaintext of private messages, media, restricted stories or call media.
2. **Local-first client.** The local encrypted database is the UI's source of truth; the network is a synchronisation mechanism.
3. **One durable truth on the server.** PostgreSQL. Everything else (Redis, pub/sub, push) is a hint that can be lost (ADR-006).
4. **Idempotency everywhere.** Every mutating operation carries a client-generated ID; retries are always safe (ADR-008).
5. **Modular monolith.** Strong module boundaries in one deployable (ADR-005, ADR-020).
6. **Boring infrastructure.** Managed Postgres/Redis/S3, containers, a load balancer. Exotic components only where the problem demands it (SFU).

---

## 2. System context

```mermaid
flowchart LR
    subgraph Users
        A[Android app]
        I[iOS app]
    end
    subgraph Pingo_Cloud[Pingo cloud]
        LB[Load balancer<br/>TLS 1.3, WebSocket]
        API[pingod<br/>Go modular monolith<br/>N instances]
        PG[(PostgreSQL<br/>system of record)]
        RD[(Redis<br/>ephemeral state + pub/sub)]
        S3[(S3-compatible<br/>object storage<br/>ciphertext media)]
        LK[LiveKit SFU cluster]
        TURN[TURN / TLS relay]
    end
    FCM[Firebase Cloud Messaging]
    APNS[Apple Push Notification service]

    A & I -- HTTPS REST + WSS --> LB --> API
    API --> PG
    API --> RD
    API -- presigned URLs --> S3
    A & I -- PUT/GET ciphertext --> S3
    A & I -- WebRTC SRTP --> LK
    A & I -. relay fallback .-> TURN
    API -- room tokens / webhooks --> LK
    API -- content-free wake-ups --> FCM --> A
    API -- content-free wake-ups / VoIP --> APNS --> I
```

**Trust boundaries.** Everything inside *Pingo cloud* is trusted for availability and access control, **not** for confidentiality of private content. FCM/APNs are untrusted third parties that only see wake-up events (ADR-013).

---

## 3. Mobile architecture

### 3.1 Layering

```mermaid
flowchart TB
    subgraph Flutter["Flutter (Dart)"]
        UI[Presentation<br/>widgets, design system, routes]
        ST[State<br/>Riverpod providers / controllers]
        FA[Feature facades<br/>per feature module]
    end
    subgraph Bridge["flutter_rust_bridge (FFI)"]
        API_RS[Typed async API + change streams]
    end
    subgraph Core["pingo_core (Rust)"]
        SYNC[Sync engine<br/>outbox, inbox, cursors, retries]
        PROTO[Wire client<br/>REST + WebSocket + Protobuf]
        CRYPTO[Crypto<br/>OpenMLS, media AEAD, device/account keys]
        STORE[Store<br/>SQLCipher + FTS5, migrations]
        MEDIA[Media pipeline<br/>chunked encrypt/decrypt, cache]
    end
    subgraph Native["Native (Swift / Kotlin)"]
        KS[Keychain / Keystore]
        NSE[iOS Notification Service Extension]
        CK[CallKit / PushKit<br/>ConnectionService]
        BG[BGTaskScheduler / WorkManager]
    end
    UI --> ST --> FA --> API_RS --> SYNC
    SYNC --> PROTO & CRYPTO & STORE & MEDIA
    CRYPTO -. key wrap callbacks .-> KS
    NSE --> Core
    BG --> Core
    CK --> FA
```

### 3.2 Flutter app structure (planned, created in Phase 1)

```
apps/mobile/lib/
├── main.dart, app.dart               bootstrap, DI (Riverpod ProviderScope), router
├── design_system/                    tokens, theme, glass surfaces, components (UI_DESIGN_SYSTEM)
├── core_bridge/                      generated FRB bindings + thin Dart wrappers
├── features/
│   ├── onboarding/   auth/   profile/   devices/
│   ├── conversations/   chat/   media/   search/
│   ├── stories/   communities/   calls/   settings/
│   └── <feature>/{data,domain,presentation}/
└── platform/                         method channels: push, callkit, share, permissions
```

**Choices (to confirm in Phase 1):** Riverpod for state/DI (compile-safe, testable without widgets), `go_router` for navigation, ARB/`intl` for localisation, `livekit_client` for calls (Phase 5). No other state-management or networking libraries in Dart — networking lives in the core.

### 3.3 Rust core responsibilities (ADR-003)

| Component | Responsibility |
|---|---|
| `store` | SQLCipher DB, schema migrations, typed queries, FTS5 maintenance, change notifications |
| `crypto` | Account Signing Key, device keys, OpenMLS provider (storage of MLS state in `store`), media AEAD, safety numbers |
| `sync` | Outbox state machine, inbox catch-up by `seq`, ack, retry/backoff, conflict rules ([OFFLINE_SYNC](OFFLINE_SYNC.md)) |
| `net` | HTTPS (rustls, certificate pinning to Pingo CA set), WebSocket, Protobuf codecs, connectivity hints from platform |
| `media` | Chunked encryption, resumable upload/download, local encrypted cache with LRU eviction |
| `ffi` | `flutter_rust_bridge` surface + C ABI for Swift/Kotlin extensions |

Concurrency: a single writer actor owns the DB connection for writes; readers use WAL. The NSE and the app coordinate via a file lock in the App Group container (Spike S-2).

### 3.4 Platform-specific integration

| Concern | iOS | Android |
|---|---|---|
| Push | APNs alert + `mutable-content` → NSE decrypts | FCM high-priority data → WorkManager expedited job |
| Calls | PushKit VoIP → CallKit (must report call immediately, iOS policy) | FCM → ConnectionService (self-managed) / full-screen intent |
| Background sync | BGAppRefreshTask (opportunistic) | WorkManager with network constraint |
| Key storage | Keychain (App Group access group) | Keystore (StrongBox if available) |
| Screenshot protection (optional setting) | Hide content on app switcher | `FLAG_SECURE` |

---

## 4. Backend architecture

### 4.1 Module map

```mermaid
flowchart LR
    subgraph pingod
        direction TB
        HTTP[HTTP router<br/>/v1 REST]
        WS[realtime<br/>WebSocket gateway]
        ID[identity<br/>accounts, usernames, auth]
        DEV[devices<br/>device registry, signed device lists, linking]
        KEYS[keys<br/>MLS KeyPackage directory]
        CONV[conversations<br/>membership, roles, requests]
        DEL[delivery<br/>MLS delivery service: seq, commits, welcomes, cursors]
        MED[media<br/>presign, quotas, lifecycle]
        STO[stories<br/>ACL, expiry, viewers]
        COM[communities<br/>roles, channels, public messages]
        CALL[calls<br/>signalling, LiveKit tokens, history]
        NOTI[notifications<br/>push tokens, wake-ups, in-app notices]
        MOD[moderation<br/>reports, blocks, rate limits, enforcement]
        PLAT[platform<br/>config, db, jobs, telemetry]
    end
    HTTP --> ID & DEV & KEYS & CONV & DEL & MED & STO & COM & CALL & NOTI & MOD
    WS --> DEL & CALL & CONV
    DEL -- domain event --> NOTI
    DEL -- domain event --> WS
    COM --> DEL
    STO --> MED
```

| Module | Owns tables (see DATABASE_DESIGN) | Key invariants |
|---|---|---|
| identity | `accounts`, `usernames`, `password_credentials`, `recovery_*` | Username uniqueness on normalised form; account deletion cascades via jobs |
| devices | `devices`, `device_lists`, `sessions`, `link_requests` | Device list version monotonic and signed by ASK |
| keys | `key_packages` | One-time KeyPackages consumed exactly once (`FOR UPDATE SKIP LOCKED`); last-resort package per device |
| conversations | `conversations`, `conversation_members`, `message_requests`, `blocks` | Membership changes must be accompanied by a matching MLS commit (validated in `delivery`) |
| delivery | `messages`, `device_cursors`, `device_inbox`, `client_msg_dedup` | Gap-free `seq`; at most one commit per epoch; idempotent submit |
| media | `media_objects` | Ciphertext only; quotas; lifecycle deletion |
| stories | `stories`, `story_audience`, `story_views`, `public_story_content` | Expiry ≤ 24 h; ACL enforced on fetch |
| communities | `communities`, `community_*`, `channels`, `public_channel_messages` | Permission checks via role bitsets; public content separated |
| calls | `calls`, `call_participants` | Tokens scoped to room + identity, ≤ 10 min TTL |
| notifications | `push_tokens`, `notifications` | No content in push payloads |
| moderation | `reports`, `moderation_actions`, `blocks` (read) | Append-only audit |

**Boundary rule.** A module exposes a Go interface (`internal/<module>/api.go`); other modules may only call that. SQL for a table lives only in its owning module. Enforced by `go vet`-style import linting (e.g. `depguard`) in CI.

### 4.2 Request processing

- **Stateless HTTP** instances; auth middleware resolves opaque token → (account, device) via Redis cache → Postgres fallback.
- **WebSocket gateway**: one connection per foreground device; heartbeats every 25 s; server holds an in-memory map `device_id → conn`. Cross-instance delivery uses Redis pub/sub channel `dev:{device_id}` carrying only "you have new data up to seq X in conversation C" hints.
- **Jobs (River)**: push fan-out, media lifecycle, story expiry, account deletion, KeyPackage replenishment reminders, retention sweeps.

---

## 5. Communication flows

### 5.1 Send a message (online)

```mermaid
sequenceDiagram
    autonumber
    participant SA as Sender app (core)
    participant API as pingod (delivery)
    participant PG as PostgreSQL
    participant RD as Redis pub/sub
    participant RB as Recipient device (online)
    participant PN as FCM/APNs
    participant RC as Recipient device (background)

    SA->>SA: Catch up conversation to latest seq/epoch
    SA->>SA: MLS-encrypt (ADR-019), assign client_msg_id (UUIDv7)
    SA->>API: WS Submit{conv_id, client_msg_id, epoch, ciphertext}
    API->>PG: BEGIN; dedup check; seq = next_seq++; INSERT message; enqueue push job; COMMIT
    API-->>SA: Ack{client_msg_id, seq, server_ts}
    API->>RD: PUBLISH dev:* hint{conv_id, seq}
    RD-->>API: (instance holding recipient socket)
    API-->>RB: NewMessages{conv_id, seq, ciphertext}
    RB->>API: DeliveredAck{conv_id, up_to_seq}
    API->>PG: UPDATE device_cursors
    Note over API,PN: River job for devices without live socket
    API->>PN: content-free wake-up
    PN-->>RC: push
    RC->>API: Fetch since cursor → decrypt → local notification → ack
```

### 5.2 Device linking (summary)

1. New device generates device keys + ephemeral X25519 key, requests a link session → server returns `link_id`; device shows QR = `{link_id, ephemeral_pub, fingerprint}`.
2. Existing device scans, derives a shared secret (X25519 + HKDF), encrypts `{ASK private key, account id, optional history snapshot key}` to the new device, posts it via `link_id`.
3. Existing device signs a new **device list** including the new device, uploads it.
4. Existing device adds the new device to every conversation's MLS group (commits), and uploads an encrypted history snapshot (if chosen) to object storage.

Full security analysis: [SECURITY_ARCHITECTURE § 5](SECURITY_ARCHITECTURE.md#5-multi-device-security).

### 5.3 Call setup (group)

Caller → `calls` module creates `call_id`, sends **Ring** over E2EE conversation + VoIP/FCM pushes → callees accept via CallKit/ConnectionService → each client requests a LiveKit token (`POST /v1/calls/{id}/join`) → connects to SFU → frame keys derived from MLS exporter → media flows. Leave/end events update `call_participants`.

---

## 6. Infrastructure

| Component | Initial choice | Notes |
|---|---|---|
| Compute | Containers (OCI) on a managed container platform or managed Kubernetes; 3× `pingod` across AZs | Must support long-lived WebSockets (no hard request timeouts); OD-08 decides provider |
| Load balancer | L7 with WebSocket support, TLS 1.3, HTTP/2 | Idle timeout ≥ 120 s |
| PostgreSQL | Managed, HA (primary + sync standby), PITR ≥ 14 days | PgBouncer (transaction mode) in front |
| Redis | Managed, single primary + replica | Loss tolerated by design |
| Object storage | S3-compatible (provider per OD-08) | Server-side encryption on; lifecycle rules |
| SFU | LiveKit, dedicated nodes with public UDP | Separate autoscaling group |
| TURN | LiveKit embedded TURN or coturn on 443/TLS | For restrictive networks |
| Secrets | Cloud secrets manager / Vault | Pepper, DB creds, APNs/FCM keys, LiveKit API secret |
| Observability | OpenTelemetry → Prometheus/Grafana/Loki/Tempo or managed equivalent | No content in telemetry |
| CI/CD | GitHub Actions (Linux for Go/Rust/Android, macOS for iOS) + Fastlane | See DEPLOYMENT_STRATEGY |

---

## 7. External dependencies

| Dependency | Purpose | Licence / cost | Risk & mitigation |
|---|---|---|---|
| Flutter SDK | UI | BSD-3 | Pin version; upgrade quarterly |
| OpenMLS | MLS | MIT | Young; pin, audit, track advisories (R-02) |
| SQLCipher | Encrypted DB | BSD-style (Community Edition) | Mature |
| flutter_rust_bridge | FFI | MIT | Spike S-1; fallback: hand-written FFI |
| LiveKit server + Flutter SDK | Calls | Apache-2.0 | Self-hosted; verify Flutter SDK licence (Spike S-5) |
| River | Jobs | MPL-2.0 (verify) | Small surface; replaceable |
| FCM / APNs | Push | Free | Single points for wake-ups; app works without push when foregrounded |
| S3-compatible storage + CDN | Media originals, delivery copies, public HLS | Usage-based (**approval**) | Egress/storage cost (R-09); CDN caches ciphertext for private media |
| SMS/OTP provider (OD-19) | Phone verification (ADR-023) | Per-message (**approval**) | SMS-pumping fraud (R-27); provider outage → voice fallback / second provider later |
| Play Integrity / App Attest | Registration attestation | Free (developer accounts) | Not available on all devices → proof-of-work fallback |
| FFmpeg (server worker only) | Public-media transcoding (ADR-024) | LGPL build, server-side only | Never shipped in the mobile binary |
| Platform codecs (MediaCodec / AVFoundation) | On-device image/video processing | OS-provided | Device fragmentation (R-25, spike S-7) |
| `cargo-deny` | Licence/advisory gate | MIT/Apache | Blocks AGPL/GPL in the app binary unless approved |

**Licence policy:** the mobile binary may only include permissive licences (MIT, BSD, Apache-2.0, ISC, Zlib, MPL-2.0 file-level) without explicit sign-off. GPL/AGPL dependencies are blocked by CI.

---

## 8. Scalability considerations

| Dimension | Approach | Known limits / next step |
|---|---|---|
| WebSocket connections | ~50–100k per instance feasible in Go with tuned memory; start conservatively at 20k/instance | Shard by device hash only if LB can't balance |
| Message write throughput | Single Postgres primary; per-conversation row lock for `seq` | ~several thousand msgs/s on mid-size instance (to be measured, NFR-10). Next: partition `messages` by `conversation_id` hash; then shard conversations across Postgres clusters |
| Hot conversations (large public channels) | Separate `public_channel_messages` table, batched sequencing | R-12 |
| Fan-out | MLS = one ciphertext per message regardless of device count; fan-out is hints + push | Push cost scales with devices |
| Storage growth | Messages deleted when all member devices have acked or after retention (OD-10) | Partition by time for cheap drops |
| Media | Direct client↔S3; CDN for public content only | Egress cost |
| Calls | LiveKit horizontal scaling with Redis-based routing | Bandwidth is main cost |
| Read path | Clients sync from local DB; server read load is mainly catch-up by `seq` (index range scans) | |

---

## 9. Environments

`local` (docker compose: Postgres, Redis, MinIO, LiveKit dev) → `dev` (shared, ephemeral data) → `staging` (prod-like, synthetic users, load tests) → `production`. Configuration via environment variables only (see `.env.example`); no secrets in the repo.

---

## 10. Architecture validation (Phase 0)

The following consistency checks were performed against the other documents:

| Check | Result |
|---|---|
| Every E2EE content type has a ciphertext-only storage path in DATABASE_DESIGN | ✅ messages, device_inbox, media_objects, stories (restricted), call keys never stored |
| Every server-readable content type is explicitly labelled and segregated | ✅ `public_channel_messages`, `public_story_content` |
| Offline sync's ordering relies only on server `seq` (not clocks) | ✅ ADR-008, OFFLINE_SYNC §6 |
| MLS commit ordering requirement satisfied by delivery module | ✅ single sequencer per conversation; epoch check on commit |
| Push payloads contain no content | ✅ ADR-013, API_SPECIFICATION §8 |
| Immediate device revocation possible | ✅ opaque tokens (ADR-015), MLS removal commit, device list re-signing |
| iOS encrypted notifications feasible | ⚠️ depends on Spike S-1/S-2 (ADR-003) |
| Group call E2EE with chosen SFU | ⚠️ depends on Spike S-5 (ADR-011) |
| No component requires storing private plaintext server-side | ✅ |
