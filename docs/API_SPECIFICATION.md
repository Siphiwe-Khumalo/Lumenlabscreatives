# Chatly — API Specification (proposed v1)

| | |
|---|---|
| Status | Phase 0 proposal — v0.1. Becomes OpenAPI 3.1 (`server/api/openapi.yaml`) and Protobuf (`proto/`) in Phase 1–2. |
| Base URL | `https://api.<domain>/v1` · WebSocket `wss://rt.<domain>/v1/ws` |

**Legend:** 🔒 = end-to-end encrypted payload (opaque bytes to server). 👁 = server-readable metadata. Every field carrying 🔒 data is `bytes` in Protobuf / base64url string in JSON.

## 1. Conventions

- JSON (`application/json`), UTF-8, `snake_case`. Binary-heavy endpoints also accept `application/x-protobuf`.
- Auth: `Authorization: Bearer <opaque access token>`. All endpoints require auth unless marked **public**.
- Idempotency: every mutating request carries `Idempotency-Key: <UUIDv7>` (stored 24 h); message submit uses `client_msg_id`.
- Pagination: cursor-based (`?cursor=…&limit=…`), or `after_seq` for message ranges.
- Versioning: URL major (`/v1`); additive changes only within a major. Clients send `Chatly-Client: ios/1.2.3 (build)`; server can return `426 upgrade_required`.
- Rate limits: `429` with `Retry-After`; headers `RateLimit-Limit/Remaining/Reset`.
- Time: RFC 3339 UTC.

## 2. Errors (RFC 9457)

```json
{ "type": "https://docs.chatly.app/errors/epoch_conflict", "title": "Epoch conflict",
  "status": 409, "code": "epoch_conflict", "detail": "Conversation is at epoch 42", "retryable": "resync",
  "trace_id": "…" }
```

| code | status | retryable | Meaning |
|---|---|---|---|
| `invalid_request` | 400/422 | no | Validation failure (`errors[]` with field paths) |
| `unauthenticated` | 401 | refresh | Token missing/expired |
| `forbidden` / `not_member` / `blocked` | 403 | no | |
| `not_found` | 404 | no | |
| `username_taken` | 409 | no | |
| `epoch_conflict` / `seq_gap` | 409 | resync | Catch up then retry |
| `gone_until_seq` | 410 | resync | Messages expired before this seq |
| `too_large` | 413 | no | |
| `rate_limited` | 429 | after | |
| `upgrade_required` | 426 | no | Client too old |
| `internal` | 500 | yes | |
| `unavailable` | 503 | yes | |

## 3. Identity & sessions

| Method | Path | Auth | Description |
|---|---|---|---|
| GET | `/usernames/{name}/availability` | public, rate-limited, attestation | `{available: bool, reason?}` |
| POST | `/accounts` | public + attestation | Register |
| POST | `/sessions` | public | Login (password) |
| POST | `/sessions/refresh` | refresh token + device signature | Rotate tokens |
| DELETE | `/sessions/current` | ✓ | Logout this device |
| POST | `/accounts/recover` | public | Recovery (recovery-key proof or email flow) |
| GET/PATCH | `/me` | ✓ | Profile & privacy settings |
| PUT | `/me/username` | ✓ re-auth | Change username |
| DELETE | `/me` | ✓ re-auth | Delete account (async job) |
| GET | `/users/{username}` | ✓ | Public profile (respecting privacy) |

`POST /accounts` request:
```json
{
  "username": "lerato.m",                     // 👁
  "password": "…",                             // 👁 (TLS only; hashed server-side)
  "display_name": "Lerato",                    // 👁
  "ask_public_key": "base64url",               // 👁 public key
  "ask_backup_ct": "base64url",                // 🔒 ASK private key encrypted under recovery key
  "recovery_auth": "base64url",                // 👁 derived secret; server stores Argon2id of it
  "device": {
    "platform": "android",
    "auth_public_key": "base64url",            // 👁
    "mls_signature_key": "base64url",          // 👁
    "name_ct": "base64url"                     // 🔒
  },
  "device_list": { "version": 1, "list_blob": "…", "signature": "…" },  // 👁 signed by ASK
  "key_packages": ["base64url", "…"],          // 👁 public MLS KeyPackages (100 + 1 last-resort)
  "attestation": { "kind": "play_integrity", "token": "…" }
}
```
Response `201`: `{ "account_id", "device_id", "access_token", "refresh_token", "expires_in": 900 }`.

## 4. Devices & keys

| Method | Path | Description |
|---|---|---|
| GET | `/me/devices` | List own devices (👁 platform, created, last_seen; 🔒 name_ct) |
| DELETE | `/me/devices/{id}` | Revoke (re-auth); server revokes sessions immediately |
| PUT | `/me/device-list` | Upload new signed device list (version must be +1) |
| GET | `/accounts/{id}/device-list` | Latest signed device list |
| POST | `/link-requests` | New device creates link session → `{link_id, expires_at}` |
| PUT | `/link-requests/{id}` | Existing device posts 🔒 `payload_ct` |
| GET | `/link-requests/{id}` | New device polls/long-polls for payload |
| POST | `/me/devices/{id}/key-packages` | Upload KeyPackages (👁 public) |
| POST | `/key-packages/claim` | `{account_ids:[…]}` → one KeyPackage per active device (consumed) |

## 5. Conversations & messages

| Method | Path | Description |
|---|---|---|
| GET | `/conversations?cursor=` | Conversations the account belongs to (👁 id, kind, members, head_seq, epoch; 🔒 meta_ct) |
| POST | `/conversations` | Create (direct/group) with initial MLS commit + Welcomes |
| GET | `/conversations/{id}` | Details |
| POST | `/conversations/{id}/members` | Add members — body includes MLS commit (🔒/👁 framing) + Welcomes |
| DELETE | `/conversations/{id}/members/{account_id}` | Remove — with MLS commit |
| GET | `/conversations/{id}/messages?after_seq=&limit=` | Range fetch (≤ 500) |
| POST | `/conversations/{id}/messages` | Submit (REST fallback for WS) |
| POST | `/conversations/{id}/ack` | `{up_to_seq}` |
| GET | `/message-requests` · POST `/message-requests/{id}/accept` · `/decline` | Message requests |
| POST | `/blocks` · DELETE `/blocks/{account_id}` | Block management |
| GET | `/inbox?since=` · POST `/inbox/ack` | device_inbox (Welcomes, link, snapshots) |

Submit body:
```json
{
  "client_msg_id": "0193…-uuidv7",   // 👁 idempotency
  "content_type": "application",      // 👁 application | commit | proposal
  "epoch": 42,                        // 👁 (also in MLS framing; server cross-checks)
  "ciphertext": "base64url",          // 🔒 MLSMessage — server never decrypts
  "welcomes": [ { "device_id": "…", "welcome": "base64url" } ]   // 🔒 only with commits that add members
}
```
Response `200/201`: `{ "seq": 1057, "server_ts": "…" }` (200 if duplicate, same body).

What the server learns from a message: conversation, sender device, size (padded), time, epoch, content_type. **Not**: whether it is text/media/reaction/edit/receipt (all `application`).

## 6. Media

| Method | Path | Description |
|---|---|---|
| POST | `/media/uploads` | `{purpose, size_bytes, encrypted: true}` → `{media_id, upload: {url, method, headers, part_size, parts[]}}` (presigned, multipart for > 8 MB) |
| POST | `/media/uploads/{id}/complete` | Finalise (ETags) |
| GET | `/media/{id}` | 302 → presigned GET (auth: must be able to reference it; for E2EE media possession of `media_id` + membership in a conversation that referenced it is not verifiable server-side, so GET URLs are capability-style: unguessable IDs, short TTL) |

Key, digest and mime type travel only inside 🔒 message content.

## 7. Stories, communities, calls, notifications (summary)

**Stories:** `POST /stories` (👁 audience kind, ACL account_ids for restricted; 🔒 content_ct / media id; public: 👁 text/style), `GET /stories/feed` (live stories visible to me, from connections + profiles I open), `GET /users/{username}/stories`, `POST /stories/{id}/views`, `GET /stories/{id}/viewers` (author only), `DELETE /stories/{id}`. Story key fan-out uses normal message submit (batch endpoint `POST /messages:batch` ≤ 500 conversations).

**Communities:** `POST/GET/PATCH/DELETE /communities[/{id}]`, `GET /communities/search?q=` (public only), `POST /communities/{id}/join` (open/request), `GET/POST /communities/{id}/join-requests[/{account}/approve|reject]`, `POST /communities/{id}/invites`, `POST /invites/{code}/accept`, roles `…/roles`, members `…/members/{account}` (kick/ban/mute/roles), channels `…/channels`, public channel messages `GET/POST /channels/{id}/public-messages` (👁 plaintext body), `PATCH/DELETE …/public-messages/{seq}`, `GET /communities/{id}/audit-log`, `GET /communities/{id}/reports`. MLS channels use the conversation endpoints.

**Calls:** `POST /calls` `{conversation_id, media}` → `{call_id}`; `POST /calls/{id}/join` → `{sfu_url, token (≤10 min)}`; `POST /calls/{id}/decline|leave`; `GET /calls?cursor=`. Ring/accept notifications go via WS + VoIP/FCM pushes; frame keys are 🔒 derived client-side (never sent to server).

**Notifications:** `PUT /me/devices/{id}/push-tokens` `{provider, token}`; `GET /notifications`; `POST /notifications/{id}/read`.

**Moderation:** `POST /reports` `{target_kind, target_ref, reason, evidence?}` — evidence is content the reporter's client chooses to disclose (👁 by design, with explicit user consent UI).

## 8. Push payloads

```json
// FCM data message (Android)
{ "message": { "data": { "v": "1", "t": "msg" }, "android": { "priority": "high", "collapse_key": "w" } } }
// APNs (iOS)
{ "aps": { "alert": { "title": "Chatly", "body": "New message" }, "mutable-content": 1 }, "v": 1, "t": "msg" }
// APNs VoIP (PushKit) — call ring only; NSE/CallKit fetch details over TLS
{ "v": 1, "t": "call", "c": "<opaque call token>" }
```
No usernames, conversation IDs or content. (VoIP needs a call reference so CallKit can be reported immediately; `c` is an opaque short-lived token, caller display name is fetched and decrypted after.)

## 9. WebSocket protocol

Single connection per device. Frames: Protobuf `Frame { uint64 id; oneof body {...} }`. Client→server requests carry `id`; server replies with same `id`.

| Direction | Frame | Fields | Notes |
|---|---|---|---|
| C→S | `Auth` | access_token, client_version | First frame within 5 s |
| C→S | `SyncHello` | cursors[(conv_id, last_seq)], inbox_since | |
| S→C | `ConversationHeads` | [(conv_id, head_seq, epoch)] | |
| C→S | `FetchRange` | conv_id, after_seq, limit | |
| S→C | `Messages` | conv_id, [ {seq, sender_device_id, content_type, epoch, server_ts, 🔒 ciphertext} ] | |
| C→S | `Submit` | client_msg_id, conv_id, content_type, epoch, 🔒 ciphertext, 🔒 welcomes[] | |
| S→C | `SubmitAck` | client_msg_id, seq, server_ts | or `Error` |
| C→S | `DeliveredAck` | conv_id, up_to_seq | |
| S→C | `DeliveryUpdate` | conv_id, account_id, delivered_up_to_seq | For sender's ticks |
| C→S / S→C | `Typing` | conv_id, state(start/stop) | 👁 ephemeral; TTL 6 s; not stored; suppressed if privacy off |
| S→C | `Presence` | account_id, online, last_seen? | Only for connections with visibility allowed |
| S→C | `InboxItem` | id, kind, 🔒 ciphertext | Welcomes etc. |
| S→C | `CallEvent` | call_id, kind(ring/accepted/ended/participant_changed) | |
| S→C | `MembershipChanged` / `DeviceRevoked` | … | Triggers client refresh |
| both | `Ping`/`Pong` | | 25 s |
| S→C | `Error` | RFC 9457-like code | |

Read receipts, reactions, edits and deletes are **not** WS frame types — they are 🔒 MLS application messages submitted with `Submit`.

## 10. Security requirements for all endpoints

TLS 1.3 only, HSTS, certificate pinning in the app (pin set with backup keys), request size limits, per-route rate limits, authorisation checked in the owning module, audit logging for admin/moderation actions, no secrets or ciphertext bodies in logs.
