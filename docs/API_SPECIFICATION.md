# Pingo — API Specification (proposed v1)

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
- Versioning: URL major (`/v1`); additive changes only within a major. Clients send `Pingo-Client: ios/1.2.3 (build)`; server can return `426 upgrade_required`.
- Rate limits: `429` with `Retry-After`; headers `RateLimit-Limit/Remaining/Reset`.
- Time: RFC 3339 UTC.

## 2. Errors (RFC 9457)

```json
{ "type": "https://docs.pingo.app/errors/epoch_conflict", "title": "Epoch conflict",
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
| POST | `/phone/verifications` | public + attestation, rate-limited | `{phone_e164, purpose: register\|phone_change\|recovery, channel: sms\|voice}` → `{verification_id, resend_after_s}`. Same response whether or not the number is registered (no enumeration) |
| POST | `/phone/verifications/{id}/check` | public, ≤ 5 attempts | `{code}` → `{phone_token}` (short-lived, single-use, bound to device) |
| GET | `/usernames/{name}/availability` | public, rate-limited, attestation | `{available: bool, reason?}` |
| POST | `/accounts` | public + attestation + `phone_token` | Register (verified phone + username + password, ADR-023) |
| POST | `/sessions` | public | Login (password) |
| POST | `/sessions/refresh` | refresh token + device signature | Rotate tokens |
| DELETE | `/sessions/current` | ✓ | Logout this device |
| POST | `/accounts/recover` | public + `phone_token` | Start recovery: recovery-key proof (immediate) or `phone_wait` (7-day waiting period, cancellable from any device) |
| PUT | `/me/phone` | ✓ re-auth + `phone_token` | Change phone number (notice to old number and devices) |
| GET | `/me/sessions` · DELETE `/me/sessions/{id}` · POST `/me/sessions:revoke-others` | ✓ (re-auth for revoke-others) | List devices/sessions; sign out one or all others |
| POST | `/me/export` | ✓ re-auth | Request export of server-held account data (async; download link to the account only) |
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
  "phone_token": "…",                          // 👁 from /phone/verifications/{id}/check; number itself never echoed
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

**Media quality additions (ADR-024, Phase 4):** one upload session per **variant** (`original`, `delivery_hd`, `delivery_low`, `thumbnail`), each its own encrypted object; `POST /media/uploads` takes `{purpose, variant, size_bytes, part_size}` and returns per-part pre-signed URLs; `GET /media/uploads/{id}` returns `parts_done` so a client can **resume** after restart; `POST …/complete` finalises one variant. Downloads support HTTP range requests for streaming chunked-encrypted fMP4. Public media (`public_channel`, public stories) is uploaded unencrypted and transcoded server-side into an HLS/CMAF ladder (`GET /media/{id}/hls/master.m3u8`, CDN-cached).

## 7. Stories, communities, calls, notifications (summary)

**Stories / status (Phase 4):** `PUT /me/status-settings` (default audience, excluded/selected lists), `PUT/DELETE /me/status-mutes/{account_id}`, `DELETE /stories/{id}` (also purges views and audience). **Stories:** `POST /stories` (👁 audience kind, ACL account_ids for restricted; 🔒 content_ct / media id; public: 👁 text/style), `GET /stories/feed` (live stories visible to me, from connections + profiles I open), `GET /users/{username}/stories`, `POST /stories/{id}/views`, `GET /stories/{id}/viewers` (author only), `DELETE /stories/{id}`. Story key fan-out uses normal message submit (batch endpoint `POST /messages:batch` ≤ 500 conversations).

**Communities:** `POST/GET/PATCH/DELETE /communities[/{id}]`, `GET /communities/search?q=` (public only), `POST /communities/{id}/join` (open/request), `GET/POST /communities/{id}/join-requests[/{account}/approve|reject]`, `POST /communities/{id}/invites`, `POST /invites/{code}/accept`, roles `…/roles`, members `…/members/{account}` (kick/ban/mute/roles), channels `…/channels`, public channel messages `GET/POST /channels/{id}/public-messages` (👁 plaintext body), `PATCH/DELETE …/public-messages/{seq}`, `GET /communities/{id}/audit-log`, `GET /communities/{id}/reports`. MLS channels use the conversation endpoints.

**Calls:** `POST /calls` `{conversation_id, media}` → `{call_id}`; `POST /calls/{id}/join` → `{sfu_url, token (≤10 min)}`; `POST /calls/{id}/decline|leave`; `GET /calls?cursor=`. Ring/accept notifications go via WS + VoIP/FCM pushes; frame keys are 🔒 derived client-side (never sent to server).

**Notifications:** `PUT /me/devices/{id}/push-tokens` `{provider, token}`; `GET /notifications`; `POST /notifications/{id}/read`.

**Moderation:** `POST /reports` `{target_kind, target_ref, reason, evidence?}` — evidence is content the reporter's client chooses to disclose (👁 by design, with explicit user consent UI).

## 8. Push payloads

```json
// FCM data message (Android)
{ "message": { "data": { "v": "1", "t": "msg" }, "android": { "priority": "high", "collapse_key": "w" } } }
// APNs (iOS)
{ "aps": { "alert": { "title": "Pingo", "body": "New message" }, "mutable-content": 1 }, "v": 1, "t": "msg" }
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

## 11. Implemented interim API (current build — `plain-v0`, NOT E2EE)

Sections 1–10 describe the target design. This section describes what `pingod` actually serves today (ADR-021, ADR-022). All paths are under `/v1`, JSON over HTTPS, bearer access token unless noted. Errors use the RFC 9457 shape from §2.

**Identity:** `GET /usernames/{name}/availability` · `POST /accounts` · `POST /sessions` · `POST /sessions/refresh` · `DELETE /sessions/current` · `GET/PATCH /me` · `GET /users/{username}` · `GET /users?q=`.

**Conversations and messages**

| Method | Path | Notes |
|---|---|---|
| GET / POST | `/conversations` | POST `{kind:"direct", username}` or `{kind:"group", title (1–80), usernames[] (≤255)}` |
| GET / PATCH | `/conversations/{id}` | PATCH (group admin): `{title?, avatar_attachment_id?}` (`""` removes the photo). Response includes `members[]` (active + invited, with `role`, `state`, `delivered_seq`, `read_seq`), `former_members[]` (id + display name only), `my_role`, `my_joined_seq`, `my_read_seq`, `unread_count`, `head_seq`, `head_rev` |
| POST | `/conversations/{id}/accept` | Accept a message request / join a group invitation |
| POST | `/conversations/{id}/leave` | Leave a group or decline an invitation; an owner leaving transfers ownership |
| POST | `/conversations/{id}/members` | Admin: `{usernames[]}` → invitations |
| DELETE / PATCH | `/conversations/{id}/members/{account_id}` | Admin: remove; PATCH `{role:"admin"\|"member"}` (owner only may demote admins) |
| GET | `/conversations/{id}/messages` | `after_seq` \| `before_seq` \| `changed_after_rev`, `limit` ≤ 500. Only `seq ≥ my_joined_seq` is visible |
| POST | `/conversations/{id}/messages` | `{client_msg_id (UUIDv7), envelope:"plain-v0", payload (base64 JSON), reply_to_seq?, attachment_id?}` — idempotent on `client_msg_id` |
| GET / PATCH / DELETE | `/conversations/{id}/messages/{seq}` | PATCH = edit (sender, ≤ 24 h, same type); DELETE = delete for everyone (sender, or group admin) |
| PUT / DELETE | `/conversations/{id}/messages/{seq}/reactions/{emoji}` | One reaction per user per emoji (idempotent); ≤ 12 distinct emoji per user per message |
| POST | `/conversations/{id}/ack` · `/read` | `{up_to_seq}` — delivery (device received) and read (user viewed) are separate |
| POST | `/conversations/{id}/search` | `{query (2–100 chars), limit?}` — body, never the URL; one conversation only |
| POST | `/conversations/{id}/attachments?kind=image\|file\|voice&purpose=message\|avatar` | Raw bytes body. Headers `X-Pingo-Filename` (percent-encoded), `X-Pingo-Duration-Ms` (voice). Limits: image 15 MB, voice 10 MB, file 25 MB. Content is sniffed and validated; images are re-encoded (metadata stripped). 415 unsupported, 413 too large, 422 corrupt |
| GET | `/attachments/{id}` · `/attachments/{id}/preview` | Authenticated; caller must be a member who can see the message (or the uploader before it is sent). `nosniff`, `CSP: sandbox`, documents as `attachment` |

Message JSON: `{conversation_id, seq, rev, client_msg_id, sender_id, type: "user"|"system", envelope, payload, created_at, edited_at?, deleted_at?, deleted_by?, reply_to?: {seq, sender_id?, payload?, attachment?, unavailable?}, attachment?: {id, kind, mime, filename?, size_bytes, width?, height?, duration_ms?, has_preview}, reactions: [{emoji, account_ids[]}]}`. Deleted messages have an empty payload.

**WebSocket** `GET /ws` (JSON text frames; first client frame is `{"type":"auth","token":…}` within 10 s).

| Direction | Frame | Notes |
|---|---|---|
| S→C | `message.new` / `message.updated` | `{conversation_id, message}`; updated covers edits, deletes and reactions. A `rev` gap means "catch up with `changed_after_rev`" |
| S→C | `delivery.update` / `read.update` | `{conversation_id, account_id, delivered_seq \| read_seq}` |
| S→C | `conversation.updated` | Membership, title, photo, roles changed — refetch the conversation |
| C→S | `typing` | `{conversation_id, state:"start"\|"stop"}` — members only, ≤ 1/s, never stored |
| S→C | `typing` | `{conversation_id, account_id, state}`; "stop" is sent automatically on disconnect; clients expire it after 6 s |
| both | `ping` / `pong` | 25 s |
