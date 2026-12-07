# Pingo — Security Architecture

| | |
|---|---|
| Status | Phase 0 baseline — v0.1. **Not reviewed by a cryptographer yet** (required before Phase 2, OD-01). |
| Decisions | ADR-003, 004, 009, 010, 011, 012, 013, 014, 015, 018, 019 |

> No proprietary cryptography. Every primitive and protocol below is standardised and implemented by maintained, reviewed libraries. Our own code composes them; that composition is what external audits must review.

## 1. Security goals

1. **Confidentiality** of private messages, media, restricted stories and call media against the server, network and push providers.
2. **Integrity & authenticity**: recipients can verify which account (and device) sent a message.
3. **Forward secrecy (FS)** and **post-compromise security (PCS)** for E2EE conversations.
4. **Device control**: users can see and revoke devices; the server cannot silently add devices (cross-signing, ADR-014).
5. **Account security** with username discovery and a verified but **private** phone number (ADR-023).
6. **Honest disclosure** of what is *not* protected (metadata, public spaces).

## 2. Threat model

| Adversary | Capabilities | In scope? | Primary defences |
|---|---|---|---|
| Passive network attacker | Observe/record traffic | Yes | TLS 1.3 + E2EE; cert pinning |
| Active network attacker | MITM, block, replay | Yes | Pinning, MLS authentication, idempotent replays |
| Malicious or compromised server / insider | Read DB, alter routing, inject devices/members, drop/reorder messages | Yes (content); partially (metadata, availability) | E2EE; signed device lists; MLS membership authentication; client detects seq gaps; safety numbers |
| Push providers (Google/Apple) | See push metadata | Yes | Content-free pushes (ADR-013) |
| Lost/stolen locked device | Physical access | Yes | OS encryption + SQLCipher + keystore; optional app lock (biometric) |
| Stolen unlocked device / malware with root | Full device access | **No** (cannot defend) | Remote revocation limits future exposure |
| Malicious conversation member | Screenshots, forward, report | Partially | E2EE does not prevent recipients sharing; message franking (OD-06) to prevent forged reports |
| Abusive users / spammers / bots | Mass registration, spam, harassment | Yes | Phone OTP + attestation, rate limits, message requests, blocks, reports, risk scoring |
| SIM-swap / recycled-number attacker | Receives OTPs for a victim's number | Yes | Phone never sufficient alone (password for login; recovery key or 7-day wait + device notices + visible key reset for recovery) |
| SMS-pumping fraudster | Triggers OTP sends to premium numbers | Yes | Country allow-list, prefix velocity caps, attestation before send, spend alarms (R-27) |
| Lawful compulsion | Demand data | Yes | Data minimisation; we can only disclose what we hold (metadata table §9) |
| Quantum adversary (harvest-now-decrypt-later) | Future decryption of recorded traffic | **Partially / open** | MLS PQ ciphersuite when standardised (OD-01) — **current residual risk** |

## 3. Authentication (ADR-015)

- Username + password → Argon2id (≥ 64 MiB, t=3) + pepper; constant-time comparison; generic error messages (no username enumeration on login; registration availability check is rate-limited and CAPTCHA/attestation-gated).
- Device authentication key (Ed25519) per device; refresh requires signed challenge → stolen refresh token alone is insufficient.
- Opaque access (15 min) and rotating refresh tokens (reuse ⇒ revoke family). Tokens hashed at rest.
- Sensitive actions (change password, add recovery email, delete account, export ASK during linking) require re-authentication within 5 minutes.
- Optional app lock (biometric/PIN) on device — local only.

### 3.1 Phone verification and phone privacy (ADR-023)

- Phone numbers are normalised to E.164 and stored as `HMAC-SHA256(k_phone, number)` for uniqueness/lookup plus a KMS-envelope-encrypted copy for sending OTPs and security notices. `k_phone` lives in the secrets manager and is rotatable (re-HMAC job).
- No endpoint returns another account's number; the owner sees it masked. Numbers never appear in logs, analytics or error reports (log-leak canary test extended to phone numbers).
- OTPs: 6 digits from a CSPRNG, stored hashed, 5-minute TTL, ≤ 5 attempts, bound to the requesting device/attestation; resend limits per number, prefix, IP, ASN and device.
- Registration risk score (attestation verdict, IP/ASN reputation, number type, velocity) decides: allow, add proof-of-work, delay, or block. New-account limits apply regardless of score.
- Security notices (new device, phone change, recovery started) go to all signed-in devices and the old number.

## 4. Device identity and key management

| Key | Algorithm | Where | Purpose |
|---|---|---|---|
| Account Signing Key (ASK) | Ed25519 | All user devices (keystore-wrapped); server holds backup encrypted under recovery key | Signs device lists |
| Device auth key | Ed25519 | One device, keystore-wrapped | Session binding |
| MLS signature key | Ed25519 (per ciphersuite) | One device | MLS credential (leaf identity) |
| MLS HPKE init/leaf keys | X25519 | OpenMLS state in SQLCipher | Key exchange |
| DB key | 256-bit random | Wrapped by Keychain/Keystore | SQLCipher |
| Media keys | 256-bit random per object | Inside E2EE messages / local DB | AES-256-GCM chunked |
| Recovery key | 128-bit random | User (offline) | Recovery auth + ASK backup decryption (HKDF-separated subkeys) |

Key lifecycle: KeyPackages rotated (one-time packages replenished when < 20 remain; last-resort package rotated monthly). MLS leaf keys updated by periodic `Update` commits (at least every 7 days of activity) for PCS.

## 5. Multi-device security

- **Linking** (SYSTEM_ARCHITECTURE §5.2): QR carries the new device's ephemeral public key **and its fingerprint**, so the server relay cannot MITM. Existing device must be unlocked and the user re-authenticated.
- **Signed device lists**: every client verifies a peer's device list signature against the peer's ASK (pinned on first contact, TOFU, verifiable with safety numbers). A device not in the signed list is never accepted into an MLS group by honest clients.
- **Revocation**: server immediately revokes sessions and push tokens; any remaining device removes the revoked leaf from all MLS groups (removal commits) and publishes a new device list. If the revoked device was compromised, PCS is restored after removal commits. Server refuses submissions from revoked devices.
- **History transfer**: encrypted snapshot (AES-256-GCM, key sent inside link payload) uploaded to object storage, deleted after download or 24 h.

## 6. End-to-end encryption architecture (ADR-004)

- **Protocol:** MLS RFC 9420, OpenMLS, ciphersuite `0x0001` (X25519/AES-128-GCM/SHA-256/Ed25519) initially.
- **Every E2EE conversation = one MLS group**; members are devices; credentials bind `device_id` and `account_id`.
- **Delivery Service (server)** responsibilities: authenticate sender device, enforce membership authorisation, linearise commits (one per epoch), store and forward ciphertext, route Welcomes, serve KeyPackages. It cannot read content.
- **Authentication Service** = signed device lists + ASK TOFU + safety numbers (and later key transparency, OD-07).
- **Application data** inside MLS: Protobuf `Content` (text, media descriptor, reply, reaction, edit, delete, receipt, story key, call key events) with padding to buckets (e.g. 256 B multiples) to reduce length leakage.
- **Encrypt at send** (ADR-019).
- **Retained epoch secrets:** clients keep decryption secrets for the last 3 epochs (or 7 days) to decrypt late messages — a bounded FS trade-off.

### 6.1 Group encryption specifics
- Group admin rights are enforced twice: server authorisation (membership table) and client-side policy in MLS GroupContext extensions (admin list), so a malicious server cannot make a non-admin's removal of members appear valid to clients.
- Large private communities: MLS up to cap (OD-05). Public channels: not E2EE (ADR-012).

### 6.2 Calls (ADR-011)
DTLS-SRTP hop-by-hop + insertable-stream frame encryption with keys from `MLS-Exporter`. Key rotates on participant join/leave. 1:1 calls use the same mechanism.

### 6.3 Stories (ADR-018)
Restricted: per-story key over 1:1 MLS conversations; Public: not E2EE.

## 7. Secure local storage (ADR-009)

SQLCipher DB, encrypted media cache, keys in Keychain/Keystore. iOS accessibility class `AfterFirstUnlockThisDeviceOnly` (required for NSE decryption while locked; trade-off: data accessible while device locked *after first unlock*). Excluded from iCloud/Google backups (`isExcludedFromBackup`, `android:allowBackup=false` / data-extraction rules). Temporary decrypted files (e.g. for video playback, document open) written to app-private cache and deleted on close; documents opened externally explicitly warn the user.

## 8. Account recovery and backups

| Scenario | Result |
|---|---|
| Lost one device, still have another | Revoke lost device; no data loss |
| Lost all devices, have recovery key | Recover account, decrypt ASK backup → contacts see no trust reset for ASK; **message history lost** (unless OD-03 backup) |
| Lost all devices, no recovery key, still has the phone number | Phone OTP + **7-day waiting period** (cancellable from any signed-in device; notices to all devices) → account and username recovered with a **new ASK** ⇒ contacts warned of identity change; **no message history** |
| Phone number changed by the user | Password re-check + OTP to the new number + notice to the old number and all devices; old number held 30 days |
| Phone number recycled to a new person | New owner can register it; the old account loses the binding (must verify a new number at next sign-in) but nothing is transferred |
| Lost everything | Account unrecoverable |

**Backups (OD-03):** none at beta. Preferred design for later: backup encrypted under a key derived from the recovery key (no server-side guessable secret). PIN-based backup requires HSM/secure-enclave guess limiting (à la Signal SVR) — complex, only with audit.

## 9. Metadata exposure

What the server **can see** (be explicit in the privacy policy):

| Data | Visible to server | Notes |
|---|---|---|
| Username, display name, avatar, bio | Yes | Profile is public-ish by design |
| Phone number | Yes (to the service only) | HMAC + encrypted at rest; never shown to other users; shared with the SMS provider when sending OTPs |
| Chat wallpapers and themes | **No** after Phase 5 sync (encrypted); device-only before | ADR-025 |
| Media variant count and sizes | Yes | Reveals e.g. "this attachment is a video with 2 renditions" (ADR-024) |
| Device list, platforms, IPs, connection times | Yes | IP logs retained ≤ 30 days |
| Who is in which conversation (account level) | **Yes** | Needed for authorisation/routing. Sealed-sender-style hiding is *not* in scope (documented limitation) |
| Sender device of each message, timestamp, size (padded) | Yes | |
| Message content, media content, reactions, read receipts, edits, group names/avatars | **No** | E2EE |
| Typing indicators | Yes (ephemeral, not stored) | Could be E2EE later |
| Delivery cursors | Yes | |
| Story audience list, viewers | Yes | ADR-018 |
| Call participants, durations, IPs (SFU) | Yes | |
| Public community / public story content | Yes | ADR-012 |

## 10. Abuse prevention (with E2EE)

- **Message requests** for unknown senders; media blurred and not auto-downloaded.
- **Rate limits** (Redis token buckets): registrations per IP/ASN, username lookups, new conversations per day (lower for new accounts), messages per second, invites.
- **Registration friction:** verified phone number (ADR-023) + Play Integrity / App Attest attestation + proof-of-work fallback + risk scoring. A phone number raises the cost of bots but SMS farms and virtual numbers exist, so OTP is **not** treated as bot protection on its own (R-05, R-27).
- **Reports** include reporter-decrypted content; future **message franking** (OD-06) to prove authenticity.
- **Metadata signals** (fan-out rate, block/report ratios) feed account restrictions — no content scanning of E2EE content.
- **Public spaces:** server-side moderation, hash matching of known CSAM for *public* media (e.g. industry hash lists — legal/vendor decision), keyword tools for community moderators.
- **Legal:** CSAM reporting obligations, online-safety laws in launch markets (OD-08/OD-09).

## 11. Moderation implications of E2EE (stated plainly)

The platform cannot proactively detect abuse in private conversations or private communities. It relies on recipients' reports and metadata. Regulators in some jurisdictions are pressing for client-side scanning; Pingo's position must be decided by leadership before launch (R-14).

## 12. Security testing

See [TESTING_STRATEGY § 7](TESTING_STRATEGY.md#7-security-testing): threat-model review per phase, SAST (gosec, cargo clippy/audit, Dart analyzer), dependency/licence gates (govulncheck, cargo-deny, osv-scanner), fuzzing of every parser of untrusted input (Go native fuzz, cargo-fuzz), MLS test vectors and interop tests, ciphertext-canary tests (AC-SEC-1/2), external crypto audit (design before Phase 2, code before v1.0), mobile app pentest (MASVS L2) and infrastructure pentest before launch, bug bounty after launch.

## 13. Unresolved security decisions

OD-01 (protocol confirmation, PQ), OD-02 (recovery channels), OD-19/OD-20 (OTP provider, contact discovery), OD-03 (backups), OD-06 (franking), OD-07 (key transparency), metadata-hiding (sealed sender) — deferred, documented limitation; iOS lock-state accessibility trade-off — accepted pending review; registration abuse without phone numbers (R-05).
