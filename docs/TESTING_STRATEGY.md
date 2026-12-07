# Pingo — Testing Strategy

| | |
|---|---|
| Status | Phase 0 baseline — v0.1 |
| Principle | A feature is "done" only when its acceptance tests run in CI (or, for device-only behaviour, in a recorded device-lab run). Never claim a feature works without that evidence. |

## 1. Test pyramid per codebase

| Layer | Go server | Rust core | Flutter app |
|---|---|---|---|
| Unit | `go test`, table-driven, race detector on | `cargo test` | `flutter test` (pure Dart) |
| Property-based | `rapid` for sequencing/permissions | `proptest` for sync engine, codecs | — |
| Fuzz | Go native fuzzing: protobuf/JSON handlers, MLS framing parser, username normaliser | `cargo-fuzz`: wire decoders, media chunk decoder, DB migration inputs | — |
| Integration | testcontainers: Postgres, Redis, MinIO | core ↔ real server (docker compose) | `integration_test` on emulators |
| Contract | OpenAPI schema validation; protobuf compatibility check (`buf breaking`) | Same proto | Generated clients |
| UI | — | — | Widget tests, golden tests (light/dark, text scale 1.0/2.0), semantics tests |
| E2E | Multi-client scenario runner (headless core clients) | | Device-lab journeys J1–J7 |

**Coverage targets:** ≥ 80% lines on `core::sync`, `core::crypto` integration, `server/internal/delivery`, `identity`; coverage is a signal, not a goal — mutation testing (`cargo-mutants`, `go-mutesting`) run monthly on those packages.

## 2. Test data and environments

Synthetic data only; no production data in non-production environments. Deterministic seeds for property tests are logged on failure. Fake clock and RNG injection in core and server (`platform/clock`).

## 3. Crypto integration testing

- RFC 9420 / OpenMLS test vectors run in CI.
- Our composition tests: device list signature verification, ghost-device rejection, removal ⇒ removed device cannot decrypt next epoch, PCS after update, Welcome handling, epoch-retention window, safety-number stability.
- Negative tests: tampered ciphertext, replayed commits, commit from non-member, wrong epoch.
- **AC-SEC-1:** canary plaintext search across `messages`, `device_inbox`, `stories`, S3 objects after E2E runs.
- **AC-SEC-2:** canary/token/key scan across all logs and traces after E2E runs.

## 4. Backend testing

Migrations tested up from empty and from previous release snapshot; lock-time check (`squawk` linter) for each migration. Authorisation matrix tests for every endpoint (who may call, on which resources). Rate-limit tests. Job idempotency tests (River jobs run twice ⇒ same result).

## 5. Offline and sync testing

1. **Deterministic simulation** (Rust): N simulated devices + in-memory server model; random schedules of send/edit/react/delete/kill/restart/disconnect/duplicate-delivery/concurrent-commit. Invariants: convergence (identical rendered state per conversation), no loss after ack, no duplicates, per-sender FIFO, causal references resolved. ≥ 10,000 seeds in nightly CI, 500 on every PR (AC-OFF-1).
2. **Real-stack chaos**: core clients against the real server via **toxiproxy** (latency, drop, reset, bandwidth), plus server instance kills and Redis flushes (must not lose messages).
3. **Device journeys**: airplane mode, app kill, reboot, Wi-Fi↔cellular, low storage — on physical Android (low/mid/high) and iOS devices.

## 6. UI, accessibility and performance testing

- Golden tests for all design-system components (both themes, 2 text scales, reduced transparency).
- Semantics tests: every interactive widget labelled; tap targets ≥ 48 dp.
- Manual TalkBack/VoiceOver script per release.
- Performance: Flutter `integration_test` with timeline tracing on reference devices — cold start (NFR-05), scroll jank (NFR-06), memory; blur budget checks (UI §5).
- Load: k6 (or Go-based harness) for REST and WebSocket: 50k connections, 2k msgs/s (NFR-10); soak 24 h on staging before each release.

## 7. Security testing

| Activity | When |
|---|---|
| Threat-model review (STRIDE on new flows) | Each phase design review |
| SAST: `gosec`, `staticcheck`, `cargo clippy -D warnings`, `dart analyze` (strict) | Every PR |
| Dependencies: `govulncheck`, `cargo audit`, `cargo deny` (advisories + **licences**: block GPL/AGPL), `osv-scanner` for Dart | Every PR + daily |
| Secret scanning (gitleaks) | Every PR, pre-commit |
| Container image scanning | Every build |
| Fuzzing (continuous) | Nightly |
| DAST against staging (OWASP ZAP baseline) | Weekly |
| External: crypto design review | Before Phase 2 |
| External: crypto code audit, mobile pentest (OWASP MASVS L2), API/infra pentest | Phase 6 |
| Bug bounty | After v1.0 |

## 8. CI gates (per PR)

Lint + format, unit tests, property tests (short), fuzz smoke (60 s per target), licence & vulnerability gates, migration lint, OpenAPI/proto compatibility, golden tests, doc link check. Merge blocked on any failure. Nightly: full simulation seeds, long fuzz, integration with emulators, load smoke.

## 9. Release testing

Release candidate checklist: all journeys J1–J7 on device matrix, upgrade test from previous version (DB migrations on device with real-size data), rollback plan, crash-free rate in staged rollout (1% → 10% → 50% → 100%).

## 11. Media quality testing (ADR-024, Phase 4)

- **Corpus:** a versioned set of real photos (HDR, panorama, portrait mode, low light, screenshots with text, HEIC, PNG with transparency, 50 MP) and videos (4K60, 1080p portrait, slow motion, high motion/confetti, dark scenes, rotated). Stored outside the repo with licences recorded.
- **Objective metrics, automated:** pixel/stream hash for Original mode; SSIMULACRA2 for images; VMAF (+ PSNR as a sanity check) for video renditions; exact dimension/aspect/orientation checks; A/V sync drift.
- **Network profiles** (emulated with toxiproxy/`tc netem` and on-device network conditioners): Wi-Fi 50 Mbps; 4G 10/3 Mbps 50 ms; 3G 1.6/0.75 Mbps 300 ms 1 % loss; lossy 5 % loss; flapping (offline every 20 s). Measure time to thumbnail, full image, video first frame, rebuffer ratio, rendition switches.
- **Failure recovery:** kill app mid-upload, toggle airplane mode, reboot device, server 5xx on a part, expired pre-signed URL — upload must resume and the message must appear exactly once.
- **Real devices required:** reference low-end Android, mid-range Android, older iPhone, current iPhone. Results recorded per release; emulator-only results do not count for acceptance.

## 12. Phase 5 specifics

- **Identity/anti-spam:** API-wide test that no response contains another account's phone number; log-leak canary extended to phone numbers and OTP codes; OTP brute force and resend limits; scripted mass-registration tests per IP/ASN/prefix; SMS-pumping simulation against the country allow-list; SIM-swap and recycled-number scenarios.
- **Offline:** AC-OFF-1 property test; on-device force-close and reboot with queued items (J2).
- **E2EE:** MLS test vectors, Android ↔ iOS ↔ multi-device interoperability, AC-SEC-1/2 canaries, independent review before any "encrypted" claim.
- **Calls:** network emulation (loss, jitter, Wi-Fi↔LTE handover), TURN-only paths, CallKit/ConnectionService edge cases.
- **Personalisation:** contrast checks across every theme × wallpaper × light/dark combination; golden tests.
- **Push:** payload inspection (no content/identifiers); delivery in foreground/background/killed states on real devices.

## 10. What Phase 0 tested

Phase 0 has no application code. Validation performed: schema load + constraint smoke tests in PostgreSQL 16, colour contrast checks, Markdown link checks, Mermaid syntax check (see README § Phase 0 validation).
