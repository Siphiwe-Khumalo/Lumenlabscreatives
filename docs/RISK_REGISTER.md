# Pingo — Risk Register

| | |
|---|---|
| Status | Phase 0 baseline — v0.1. Review at the start and end of every phase. |
| Scale | Likelihood (L) and Impact (I): 1 (low) – 5 (very high). Score = L × I. |

| ID | Risk | L | I | Score | Mitigation | Owner | Status |
|---|---|---|---|---|---|---|---|
| R-01 | E2EE integration error (our composition of MLS, device lists, history transfer) undermines confidentiality | 3 | 5 | 15 | External design review before Phase 2, code audit Phase 6; minimal custom crypto surface; test vectors; canary tests | Tech lead / crypto eng | Open |
| R-02 | OpenMLS vulnerabilities or immaturity (Feb-2026 advisory precedent) | 3 | 4 | 12 | Pin versions, watch advisories, `cargo audit` gate, ability to ship hotfix releases quickly, forced-upgrade mechanism | Crypto eng | Open |
| R-03 | Flutter↔Rust FFI and iOS NSE integration harder than expected | 3 | 4 | 12 | Spikes S-1/S-2 before commitment; fallback to generic notifications | Mobile lead | Open |
| R-04 | Offline sync bugs cause duplicates/loss/reordering | 3 | 5 | 15 | Deterministic simulation + chaos tests; server dedup; gap detection | Core lead | Open |
| R-05 | Username-only signup enables mass bot/spam accounts | 4 | 4 | 16 | Attestation, PoW, rate limits, message requests, new-account limits, reputation signals | Backend lead / T&S | Open |
| R-06 | Users lose message history (lost devices, no backup) → negative reviews | 4 | 3 | 12 | Clear onboarding messaging, device linking prompts, OD-03 backup in v1.x | Product | Open |
| R-07 | Users lose recovery key → permanent account loss | 4 | 3 | 12 | Confirmation step, reminders, optional email (OD-02), multiple linked devices | Product | Open |
| R-08 | Moderation failures in public communities/stories (illegal content, harassment) | 3 | 5 | 15 | Server moderation for public content, report flows, T&S staffing, hash matching vendor, community tools | T&S | Open |
| R-09 | Infrastructure cost (calls bandwidth, media egress) exceeds budget | 3 | 4 | 12 | Cost model before Phase 5, lifecycle rules, compression, P2P option, OD-18 | Eng manager | Open |
| R-10 | Platform policy changes (iOS PushKit/CallKit rules, Android background limits, store review) | 3 | 4 | 12 | Follow guidelines strictly; native integration expertise; buffer in schedule | Mobile lead | Open |
| R-11 | Glass UI causes jank/battery drain on low-end Android | 3 | 3 | 9 | Spike S-3, strict budgets, automatic opaque fallback | Design + mobile | Open |
| R-12 | Hot public channels/large groups overload single-sequencer design | 2 | 4 | 8 | Separate public table, batching, partitioning; load tests in Phase 4 | Backend lead | Open |
| R-13 | Harvest-now-decrypt-later (no PQ MLS ciphersuite yet) | 2 | 4 | 8 | Track IETF PQ MLS work; migration plan to hybrid ciphersuite; document residual risk | Crypto eng | Accepted (temporarily) |
| R-14 | Regulatory pressure on E2EE (client-side scanning mandates, online safety laws, CSAM obligations) in launch markets | 3 | 5 | 15 | Legal review per market (OD-08/09); leadership position documented before launch | Leadership / legal | Open |
| R-15 | "Pingo" trademark/name conflict. Web search (2026-12-04, not a legal clearance) found: **Pingo AI** language-learning app (chat-style, in many App Stores incl. ZA) with a pending US "PINGO AI" application for mobile apps; **The Routing Company** US "PINGO" marks (2022) incl. downloadable mobile software (vehicle navigation). No consumer messaging app named exactly "Pingo" found. Name was previously "Chatly" (dropped, generic) | 3 | 4 | 12 | Professional trademark clearance (ZA CIPC, USPTO, EUIPO, WIPO; classes 9, 38, 42, 45) **before** branding spend; check domains/handles; fallback variants ("Pingo Chat", "Pingoo") | Product / legal | Open |
| R-16 | Key person risk: crypto/Rust expertise concentrated in one engineer | 3 | 4 | 12 | Pairing, documentation, external advisor | Eng manager | Open |
| R-17 | Scope too large for team (6 major feature areas incl. calls) → late or low-quality launch | 4 | 4 | 16 | Closed beta after Phase 2; consider shipping v1.0 without groups calls or communities if schedule slips; strict phase gates | Product | Open |
| R-18 | Metadata exposure (who talks to whom) criticised or compelled | 3 | 3 | 9 | Minimise retention; honest privacy policy; evaluate sealed-sender approaches post-v1.0 | Security | Open |
| R-19 | Dependency licence contamination (e.g. AGPL libsignal) | 2 | 4 | 8 | `cargo deny` / licence gates; ADR-004 | Tech lead | Mitigated by design |
| R-20 | Third-party push (FCM/APNs) outage or policy change | 2 | 3 | 6 | App functions when foregrounded via WS; monitor | Backend lead | Open |
| R-21 | Data-protection non-compliance (POPIA, GDPR, etc.) in launch markets | 3 | 4 | 12 | DPIA before beta; data map from DATABASE_DESIGN; retention enforcement | Legal / security | Open |
| R-22 | No macOS/iOS build capability yet; mobile toolchains absent in current environment | 5 | 2 | 10 | Provision macOS CI and developer machines before Phase 1 | Eng manager | Open |
| R-23 | Interim build stores server-readable messages, attachments and filenames (plain-v0) on a single host | 4 | 4 | 16 | In-app warning in every chat; no push; no content in logs; authenticated, membership-checked downloads; EXIF stripping; do not run with real users until E2EE (Phase 5) or explicit acceptance; back up and protect `PINGO_MEDIA_DIR` | Backend lead / security | Open |

## Top risks (score ≥ 15)

R-05, R-17 (16); R-01, R-04, R-08, R-14 (15); R-15 (12) remains a launch blocker until legal clearance. These need explicit owners and mitigation progress reported at each phase gate.
