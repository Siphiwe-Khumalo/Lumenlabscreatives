# Chatly — Deployment Strategy

| | |
|---|---|
| Status | Phase 0 baseline — v0.1. Cloud provider undecided (OD-08); designs are provider-neutral. |

## 1. Environments

| Env | Purpose | Data | Deploy trigger |
|---|---|---|---|
| local | Developer machine: `infra/compose.yaml` (Postgres, Redis, MinIO, LiveKit dev, mail catcher) | Synthetic | manual |
| dev | Integration of main branch | Synthetic, wiped weekly | Every merge to `main` |
| staging | Production-like, load tests, beta app builds | Synthetic + internal testers | Tagged release candidate |
| production | Users | Real | Manual approval of a promoted staging artifact |

The same container image digest moves from staging to production (build once, promote).

## 2. Server deployment

- **Artifact:** distroless/static container with `chatlyd`, non-root, read-only FS, SBOM attached, image signed (cosign).
- **Topology (v1.0):** ≥ 3 `chatlyd` instances across ≥ 2 availability zones behind an L7 load balancer supporting WebSockets; managed PostgreSQL (HA + PITR 14 d) with PgBouncer; managed Redis; S3-compatible storage; LiveKit SFU node group with public UDP; TURN on TCP/TLS 443.
- **IaC:** OpenTofu (Terraform-compatible) under `infra/tofu/`; no click-ops in staging/production.
- **Rollout:** rolling deploy with connection draining — instances send WS `GoAway{reconnect_after_ms}` with jitter, wait up to 60 s, then stop. Clients reconnect and catch up (OFFLINE_SYNC §11), so deploys do not lose messages.
- **Migrations:** expand → deploy → contract pattern; migrations run as a separate job before the rollout; must be backward compatible with the previous binary.
- **Rollback:** previous image redeploy (migrations are additive so rollback is safe); feature flags (server-side config table) for risky features.

## 3. Configuration and secrets

- 12-factor: configuration via environment variables (see `/.env.example`), validated at startup (fail fast).
- Secrets (DB password, password pepper, APNs key, FCM service account, LiveKit API secret, S3 credentials) only in the cloud secrets manager, injected at runtime; never in images or the repo; rotation runbooks for each.
- Signing keys for app releases stored in CI secret store / Play App Signing; iOS certificates managed with Fastlane match (encrypted repo) or App Store Connect API keys.

## 4. Mobile release pipeline

- CI: GitHub Actions — Linux runners for Android, macOS runners for iOS (no macOS available in the Phase 0 environment).
- Fastlane lanes: `beta` (Firebase App Distribution / TestFlight), `release` (Play staged rollout / App Store phased release).
- Versioning: semantic version + monotonically increasing build number; Rust core version embedded and reported in `Chatly-Client`.
- Server enforces a minimum supported client version (`426 upgrade_required`) for protocol-breaking changes; protocol changes must support N-1 client versions for ≥ 60 days.
- Store compliance: encryption export declaration (`ITSAppUsesNonExemptEncryption`, US EAR mass-market classification / annual self-classification report as applicable, French ANSSI declaration if distributing in France) — **legal confirmation required**; privacy nutrition labels / Play data-safety form; in-app account deletion; UGC reporting/blocking; age rating.

## 5. Observability

- OpenTelemetry traces/metrics/logs; Prometheus-compatible metrics; structured JSON logs.
- **Redaction policy:** never log ciphertext bodies, tokens, keys, passwords, push tokens, IP addresses beyond 30-day security logs; usernames only in security/audit logs.
- SLOs: API availability 99.9%, message submit p95 latency, WS connect success rate, push wake-up latency, sync catch-up time. Alerting on SLO burn rates.
- Mobile: crash reporting via a privacy-reviewed provider (Sentry self-hosted or Firebase Crashlytics) with **no message content and scrubbed breadcrumbs**; opt-in analytics only, minimal event set.

## 6. Data protection operations

- Backups: Postgres PITR 14 days + daily snapshots 30 days (encrypted); quarterly restore drills. Note: restoring a backup rolls back `seq` — runbook: put delivery in read-only mode, notify clients (`head_seq` regression handling in OFFLINE_SYNC F12).
- Object storage lifecycle rules per DATABASE_DESIGN §7.
- Region selection and data residency per OD-08 (e.g. POPIA, GDPR obligations depending on markets).

## 7. Incident response

On-call rotation from beta; severity levels; runbooks: database failover, Redis loss (expected harmless), push provider outage, LiveKit node failure, credential leak (rotate pepper ⇒ only affects new hashes; force password reset if DB leak suspected), compromised signing key, security disclosure handling (`security.txt`, 90-day policy).

## 8. Cost drivers (to model before Phase 5, OD-18)

Call bandwidth (SFU/TURN egress) ≫ media storage egress > compute > database. Mitigations: SFU simulcast + adaptive layers, P2P 1:1 option (OD-04), aggressive media lifecycle, image compression defaults.
