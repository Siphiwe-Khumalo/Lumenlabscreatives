# Chatly — Product Requirements

| | |
|---|---|
| Status | Phase 0 baseline — v0.1 (draft for review) |
| Owner | Product / Technical Lead |
| Related | [SYSTEM_ARCHITECTURE](SYSTEM_ARCHITECTURE.md) · [SECURITY_ARCHITECTURE](SECURITY_ARCHITECTURE.md) · [DEVELOPMENT_ROADMAP](DEVELOPMENT_ROADMAP.md) · [ARCHITECTURAL_DECISIONS](ARCHITECTURAL_DECISIONS.md) |

Conventions used in this document:

- **MUST / SHOULD / MAY** follow RFC 2119 meaning.
- Requirement IDs (`FR-MSG-03`) are stable and are referenced from the roadmap, tests and risk register.
- Items tagged **[Assumption]** have not been confirmed by the product owner. Items tagged **[Open: OD-nn]** are unresolved and tracked in [ARCHITECTURAL_DECISIONS.md § Open decisions](ARCHITECTURAL_DECISIONS.md#open-decisions).

---

## 1. Product vision

> **Chatly — "Stay close. Stay connected."**
> Communication should be effortless, private and accessible without unnecessary complexity.

Chatly is a conversation-first social messaging platform for Android and iOS. People find each other by **username**, not phone number. Private conversations are **end-to-end encrypted by default**. The app **keeps working when the network doesn't**: you can read your history, write messages and queue media while offline, and Chatly delivers them reliably and in order when connectivity returns.

Chatly deliberately rejects engagement-driven social mechanics. There are **no followers, follower counts, influencer rankings, popularity metrics or algorithmic feeds**. Stories and communities exist to support conversation between people who already have a reason to talk.

### 1.1 Differentiators

1. **Username-only identity.** No mandatory phone number or email. Lower barrier for people who share phones, change numbers often, or don't want to expose a phone number to strangers.
2. **Dependable offline behaviour.** Local-first app: full read access offline, a durable outgoing queue, exactly-once visible delivery, stable ordering. (This is *not* off-grid messaging — see §6.)
3. **Private by default, honest about limits.** E2EE for private conversations, with clear in-product labelling where content is *not* end-to-end encrypted (public community channels, public stories).
4. **Calm, premium interface.** Frosted-glass visual language used with restraint, accessible in both themes.

### 1.2 Non-goals

- Not a WhatsApp/Telegram/WeChat clone and not affiliated with any of them.
- Not a broadcast/creator platform. No follower graph, no reach metrics, no ranking of people.
- Not an off-grid mesh messenger. Bluetooth / Wi-Fi Direct / nearby transport is **out of scope** for the initial product.
- No payments, mini-apps, bots marketplace or ads in the initial scope.

---

## 2. Target users

| Persona | Description | Key needs |
|---|---|---|
| **P1 — Connected everyday user** | 18–40, smartphone-first, uses several messaging apps | Fast messaging, media, groups, calls, stories with friends |
| **P2 — Intermittent-connectivity user** | Prepaid data, patchy mobile coverage, commutes through dead zones, shares Wi-Fi | Compose and read offline, reliable delivery later, low data usage, small media sizes |
| **P3 — Privacy-conscious user** | Does not want to share phone number with strangers or communities | Username identity, E2EE, control over who can contact them and see stories |
| **P4 — Community organiser** | Runs a club, class, neighbourhood or interest group | Communities with channels, announcements, roles, moderation, join approval |
| **P5 — Multi-device user** | Phone + tablet (desktop later) | Linked devices with consistent history and secure revocation |

**[Assumption]** Initial launch markets and minimum user age are not yet decided ([Open: OD-08](ARCHITECTURAL_DECISIONS.md#open-decisions), [OD-09](ARCHITECTURAL_DECISIONS.md#open-decisions)). The P2 persona strongly influences media compression defaults and data-usage requirements.

---

## 3. Functional requirements

### 3.1 Identity, accounts and profiles (Phase 1)

| ID | Requirement | Priority |
|---|---|---|
| FR-ID-01 | A user MUST be able to create an account with a **username** and a password, without phone number or email. | MVP |
| FR-ID-02 | Usernames MUST be globally unique, case-insensitive, 3–30 characters from `a–z 0–9 _ .`, not starting/ending with `.` and with no consecutive `.` (homoglyph and impersonation resistance). | MVP |
| FR-ID-03 | A reserved-username list MUST block brand, system and impersonation-prone names (`admin`, `support`, `chatly*`, etc.). | MVP |
| FR-ID-04 | Users MUST have a separate **display name** (1–64 Unicode chars, not unique) and optional avatar and short bio (≤160 chars). | MVP |
| FR-ID-05 | At registration the app MUST generate a **recovery key** and require the user to confirm they have stored it before the account is usable. | MVP |
| FR-ID-06 | A user MAY add an optional, verified email for account recovery. **[Open: OD-02]** | MVP (if accepted) |
| FR-ID-07 | Users MUST be able to change their username subject to a cooldown; the old username is held (not re-assignable) for 30 days. **[Open: OD-16]** | v1.0 |
| FR-ID-08 | Users MUST be able to link additional devices by scanning a QR code on an existing device. | MVP |
| FR-ID-09 | Users MUST be able to see and revoke linked devices. Revocation MUST take effect server-side immediately and remove the device from all E2EE groups. | MVP |
| FR-ID-10 | Users MUST be able to delete their account from inside the app (also an App Store requirement). | MVP |
| FR-ID-11 | Users MUST be able to block and report other users. | MVP |
| FR-ID-12 | Privacy settings MUST control: who can message me (everyone → message requests / nobody), who can see my avatar and bio, read receipts on/off, typing indicators on/off, last-seen on/off. | MVP |
| FR-ID-13 | Messages from people you have no conversation with MUST arrive as **message requests**, which can be accepted, deleted or reported/blocked. Media in requests is not auto-downloaded. | MVP |

**Definition — "connection".** Because Chatly has no follow graph and no phone contacts, a *connection* is any account with which the user has an **accepted** one-to-one conversation. Connections are the default audience for stories and the basis for "who can see my profile photo" settings.

### 3.2 Messaging (Phase 2)

| ID | Requirement | Priority |
|---|---|---|
| FR-MSG-01 | One-to-one conversations, E2EE by default, with no option to disable E2EE. | MVP |
| FR-MSG-02 | Group conversations, E2EE, up to **256 members** at MVP (cap revisited after load and MLS commit-cost testing). **[Open: OD-17]** | MVP |
| FR-MSG-03 | Text messages up to 8,000 characters, with links (no server-side link previews; previews generated by the sender's device, opt-in). | MVP |
| FR-MSG-04 | Voice notes up to 15 minutes, with waveform and playback speed. | MVP |
| FR-MSG-05 | Images, videos and documents. Default limits: image ≤ 25 MB original, video ≤ 100 MB, document ≤ 100 MB. Images/videos compressed by default with an "original quality" option. | MVP |
| FR-MSG-06 | Reply to a specific message (quoted). | MVP |
| FR-MSG-07 | Emoji reactions; one reaction per user per message (replaceable). | MVP |
| FR-MSG-08 | Edit own text messages within 24 hours; edit history visible as "edited". | MVP |
| FR-MSG-09 | Delete for me (any time); delete for everyone (own messages, within 48 hours; group admins for any message in groups they administer). | MVP |
| FR-MSG-10 | Typing indicators (respecting privacy setting). | MVP |
| FR-MSG-11 | Delivery receipts (per recipient device aggregated per user) and read receipts (respecting privacy setting; reciprocal). | MVP |
| FR-MSG-12 | **On-device** full-text search of message history present on the device. | MVP |
| FR-MSG-13 | History synchronisation across the user's linked devices (see [OFFLINE_SYNC § Multi-device](OFFLINE_SYNC.md#9-multi-device-reconciliation)). | MVP |
| FR-MSG-14 | Group administration: name, avatar, description, add/remove members, admin roles, invite links (revocable). | MVP |
| FR-MSG-15 | Mute, archive, pin conversations. | MVP |
| FR-MSG-16 | Disappearing messages per conversation (off / 24 h / 7 d / 90 d). | v1.0 |
| FR-MSG-17 | Safety-number / key verification screen per contact. | MVP |

### 3.3 Offline functionality (Phase 2)

| ID | Requirement |
|---|---|
| FR-OFF-01 | All previously synced conversations, messages and downloaded media MUST be readable without connectivity. |
| FR-OFF-02 | Users MUST be able to compose and "send" text, voice notes, media, reactions, edits and deletions while offline; these are queued durably and survive app kill and device reboot. |
| FR-OFF-03 | Queued items MUST be sent automatically when connectivity returns, without user action, in the order they were created per conversation. |
| FR-OFF-04 | Each message MUST appear exactly once to every recipient, regardless of retries (idempotent send). |
| FR-OFF-05 | The UI MUST show per-message state: *queued* → *sent (server accepted)* → *delivered* → *read*, and *failed* with retry action for permanent failures. |
| FR-OFF-06 | Messages received while the device was offline MUST be fetched and placed in a stable, server-defined order. |
| FR-OFF-07 | Offline-composed edits/deletes of messages that are themselves still queued MUST be collapsed locally before sending. |
| FR-OFF-08 | The app MUST clearly communicate that messages are delivered **only when both the sender and the server, and later the recipient and the server, have connectivity**. |

### 3.4 Stories (Phase 3)

| ID | Requirement |
|---|---|
| FR-STO-01 | Photo, video (≤ 30 s per segment) and text stories (styled background). |
| FR-STO-02 | Stories expire **24 hours** after posting; expired stories are deleted from the server and from viewers' devices. |
| FR-STO-03 | Audience options: **Connections** (default), **Close list** (custom list), **Connections except…**, **Public** (anyone who opens the author's profile or a community they share, where permitted). |
| FR-STO-04 | Viewers can react (emoji) and reply; replies and reactions arrive in the author's **private one-to-one conversation** with the viewer. |
| FR-STO-05 | The author can see the list of viewers. There is **no public view count**. |
| FR-STO-06 | Users can mute a person's stories and hide their own stories from specific people. |
| FR-STO-07 | Public stories are not end-to-end encrypted and are subject to moderation; this MUST be stated in the audience picker. |
| FR-STO-08 | There is **no global or algorithmic story discovery feed**. Public stories are reachable only via the author's profile. **[Open: OD-14 for viewer privacy]** |

### 3.5 Communities (Phase 4)

| ID | Requirement |
|---|---|
| FR-COM-01 | Create public and private communities with name, handle, description, avatar and rules. |
| FR-COM-02 | Public communities are discoverable by search (name/handle/topic tags). Private communities are not discoverable. |
| FR-COM-03 | Join modes: open (public only), request-to-join with admin approval, invite-link, direct invite. |
| FR-COM-04 | Roles: Owner, Admin, Moderator, Member, plus custom roles; permissions are assignable per role and overridable per channel. |
| FR-COM-05 | Multiple channels per community: discussion channels and **announcement** channels (only permitted roles can post). |
| FR-COM-06 | Moderation: delete messages, mute/timeout, kick, ban, slow mode, report queue, audit log of moderator actions. |
| FR-COM-07 | Members can report messages and members to community moderators and/or to Chatly Trust & Safety. |
| FR-COM-08 | **Public community channels are server-readable (not E2EE)**; private community channels are E2EE up to a size cap **[Open: OD-05]**. The encryption status MUST be shown in the channel header. |
| FR-COM-09 | Community member lists do not expose follower-style counts beyond a plain member count; there are no member popularity rankings. |

### 3.6 Voice and video calls (Phase 5)

| ID | Requirement |
|---|---|
| FR-CALL-01 | One-to-one voice and video calls, E2EE. |
| FR-CALL-02 | Group voice and video calls from group conversations, up to **16 video / 32 audio participants** initially, E2EE (frame encryption). |
| FR-CALL-03 | Incoming call UI through **CallKit** (iOS) and a **self-managed ConnectionService / full-screen intent** (Android), including lock screen. |
| FR-CALL-04 | Mute/unmute, camera on/off, front/back camera, speaker/earpiece/Bluetooth routing. |
| FR-CALL-05 | Automatic reconnection after network change (Wi-Fi ↔ mobile) within 15 s without the user redialling. |
| FR-CALL-06 | Call history per conversation and globally (stored locally; server keeps minimal call metadata for signalling and abuse prevention, see DATABASE_DESIGN). |
| FR-CALL-07 | Calls require connectivity. The app MUST NOT offer calling while offline; it MAY offer to send a voice note instead. |

---

## 4. Non-functional requirements

| ID | Category | Requirement |
|---|---|---|
| NFR-01 | Security | Private conversation content, media, story content (non-public) and call media MUST be E2EE using established, publicly reviewed protocols ([SECURITY_ARCHITECTURE](SECURITY_ARCHITECTURE.md)). No proprietary cryptography. |
| NFR-02 | Privacy | The server MUST never require or store plaintext of private messages. Server-readable metadata is minimised and documented ([SECURITY_ARCHITECTURE § Metadata](SECURITY_ARCHITECTURE.md#9-metadata-exposure)). |
| NFR-03 | Reliability | Zero message loss after server acknowledgement (durably committed to PostgreSQL before ACK). |
| NFR-04 | Latency | Online send→recipient-receive p95 ≤ 500 ms within a region; p99 ≤ 1.5 s. |
| NFR-05 | Cold start | App usable (conversation list rendered from local DB) ≤ 1.5 s p75 on mid-range Android (reference: 4 GB RAM, 2021-era SoC). |
| NFR-06 | Scroll performance | Conversation and chat lists at 60 fps on reference devices; no blur effects in scrolling list cells. |
| NFR-07 | Data usage | Default image upload ≤ 1600 px long edge; voice notes Opus ~24 kbps; "data saver" mode disables auto-download on mobile data. |
| NFR-08 | Battery | No persistent background socket on mobile; background work via platform push and OS schedulers. |
| NFR-09 | Availability | 99.9% monthly API/WebSocket availability target at v1.0 (99.5% during beta). |
| NFR-10 | Scalability | Architecture validated by load test to 50k concurrent WebSocket connections and 2k messages/s on the v1.0 production footprint, with a documented path beyond. |
| NFR-11 | Accessibility | WCAG 2.2 AA equivalent: text contrast ≥ 4.5:1, dynamic type up to 200%, screen reader labels on all controls, reduced-motion and reduced-transparency respected. |
| NFR-12 | Localisation | All strings externalised (ARB). English at launch; RTL layout supported structurally. **[Assumption]** |
| NFR-13 | Compliance | In-app account deletion, UGC reporting/blocking (App Store / Play policies), privacy policy, encryption export classification, data-protection law applicable to launch markets **[Open: OD-08]**. |
| NFR-14 | Observability | Structured logs, metrics and traces with **no message content, keys or tokens** ever logged. |
| NFR-15 | Maintainability | Modular monolith with enforced module boundaries; documented ADRs; ≥ 80% line coverage on core sync and crypto-integration logic. |

---

## 5. User journeys

### J1 — Sign up and first conversation
1. Install → "Create account" → choose username (live availability check, rate-limited) → password.
2. App generates device keys and account signing key locally, registers device.
3. App shows the **recovery key**; user must re-enter 4 random words / characters to confirm it was saved.
4. Set display name and optional avatar.
5. Search a username → open profile → "Message". First message creates a **message request** on the recipient side.
6. Recipient accepts → both are now *connections*; conversation is fully active.

**Acceptance:** completed in ≤ 2 minutes by a first-time test user; no phone/email asked; recovery key confirmation cannot be skipped.

### J2 — Messaging through a dead zone (P2)
1. User on a train loses connectivity mid-conversation; banner "Offline — messages will send when you're back online".
2. User writes three messages, records a voice note, reacts to an older message.
3. User force-closes the app; device reboots.
4. Connectivity returns; app (foreground or OS background task) drains the queue: items are sent in creation order; each appears once on the recipient's devices; ticks progress queued → sent → delivered.

**Acceptance:** verified by automated network-partition tests ([TESTING_STRATEGY § Offline](TESTING_STRATEGY.md#5-offline-and-sync-testing)); no duplicates, no reordering within the conversation, no loss after reboot.

### J3 — Linking a tablet (P5)
1. On tablet: "Link to existing account" → shows QR.
2. On phone: Settings → Linked devices → Scan → confirm device name.
3. Phone signs the new device into the account, transfers an encrypted history snapshot (user chooses: none / last 90 days / all) directly via the server relay.
4. Tablet joins all conversations' E2EE groups; contacts see "a new device was added" (subtle, in the safety-number screen).

**Acceptance:** tablet shows chosen history; new messages arrive on both; revoking the tablet from the phone stops delivery to it within 5 s of revocation while online.

### J4 — Posting a story to connections
Camera → capture → text overlay → audience "Connections (default)" → post. Viewers see the ring on the author's avatar in the conversation list/story bar; replies arrive in the 1:1 chat. Story disappears after 24 h.

### J5 — Running a community (P4)
Create community → set public/private → create channels (#announcements as announcement-only, #general) → share invite link → approve join requests → assign a moderator → handle a report from the moderation queue.

### J6 — Group video call
From group chat → call button → participants receive CallKit/ConnectionService ringing → join → toggle camera/mic → network switches Wi-Fi→LTE → call recovers automatically.

### J7 — Lost phone, account recovery
User loses only device → installs on new phone → "Recover account" → username + recovery key (or optional email flow if enabled, OD-02) → new device keys; old device revoked; contacts see safety number change. **Message history is not recoverable unless an encrypted backup exists (OD-03).** This MUST be explained at sign-up and when showing the recovery key.

---

## 6. Feature boundaries and honest limitations

| Topic | What Chatly does | What Chatly does **not** do |
|---|---|---|
| Offline | Read history, compose, queue, retry, sync on reconnect | Deliver messages without *any* network path. Two phones with no internet cannot exchange messages (no Bluetooth/Wi-Fi Direct in scope). A message composed offline reaches the recipient only after the sender reconnects **and** the recipient connects. |
| Search | Searches messages stored on the current device | Server-side search of private messages (impossible under E2EE). History not on the device is not searchable. |
| Delete for everyone | Sends an authenticated deletion request honoured by compliant Chatly clients | Guarantee erasure from a recipient's device that is modified, offline forever, or was screenshotted. |
| History on new device | Device-to-device encrypted transfer from an existing device | Server-side history restore (server cannot decrypt). If all devices are lost and no backup exists, history is gone. |
| Moderation in E2EE spaces | User reports (reporter shares the content); metadata-based abuse signals; community moderator tools | Proactive server-side content scanning of E2EE conversations. |
| Public communities / public stories | Clearly labelled as **not end-to-end encrypted**; server-side moderation possible | Pretend to be private. |
| Social graph | Connections = accepted conversations | Followers, follower counts, rankings, recommended people, algorithmic feeds. |

---

## 7. MVP definition

Two release gates are defined.

### 7.1 Closed beta ("MVP") — end of Phase 2
Scope: FR-ID-01…06, 08…13; FR-MSG-01…15, 17; FR-OFF-01…08. Stories, communities and calls not included.

**MVP acceptance criteria**
1. Two users on different platforms (Android + iOS) can register with username only, connect, and exchange text, voice notes, images, video and documents end-to-end encrypted, verified by inspection that server storage contains only ciphertext (automated test against the DB).
2. Group of 50 members across ≥ 100 devices: messages, edits, deletes, reactions converge to identical state on all devices in the network-chaos test suite.
3. Offline journey J2 passes on physical Android and iOS devices.
4. Linked device journey J3 passes, including revocation.
5. Independent review of the E2EE integration design completed with no open high-severity findings (full code audit is a Phase 6 gate).
6. Crash-free sessions ≥ 99.5% across beta cohort for 2 consecutive weeks.

### 7.2 Public release v1.0 — end of Phase 6
All MUST requirements in §3–§4; external cryptographic and application security audits completed and high/critical findings fixed; store compliance complete; load test (NFR-10) passed.

---

## 8. Acceptance criteria by feature area (summary)

Detailed per-phase criteria live in [DEVELOPMENT_ROADMAP.md](DEVELOPMENT_ROADMAP.md). Cross-cutting criteria:

- **AC-SEC-1:** Automated test inspects `messages.ciphertext` and media objects for a known plaintext canary and fails if found.
- **AC-SEC-2:** Logs from an end-to-end test run are scanned for canary plaintext, tokens and key material; must be empty.
- **AC-OFF-1:** Under randomised disconnects, kills and duplicate deliveries (≥ 10,000 iterations of the property-based sync test), every device converges and no message is duplicated or lost.
- **AC-A11Y-1:** All screens pass automated semantics checks and manual TalkBack/VoiceOver walkthrough; dynamic type 200% produces no clipped primary text.
- **AC-PERF-1:** NFR-04/05/06 measured on reference devices in CI-adjacent device lab runs before each beta release.

---

## 9. Out of scope (initial release)

Bluetooth/Wi-Fi Direct/mesh; desktop and web clients (architecture must not preclude them — [Open: OD-13]); payments; bots/integrations; message scheduling; cloud message backup (pending OD-03); live location; polls (candidate v1.x); public story discovery; any follower/popularity mechanics.
