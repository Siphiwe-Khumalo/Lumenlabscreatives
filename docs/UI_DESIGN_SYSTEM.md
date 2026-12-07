# Pingo — UI Design System

| | |
|---|---|
| Status | Phase 0 direction — v0.1. Values are **proposals** pending a brand designer (OD-12). Colour pairs below were contrast-checked by script (`tools/check_contrast.py`). |
| Implementation | `apps/mobile/lib/design_system/` (Phase 1) |

## 1. Brand direction

**Personality:** warm, calm, trustworthy, quietly premium. Pingo should feel like frosted glass over soft daylight — depth through layering, not decoration.

**Do:** generous spacing, one accent colour used sparingly, real content (photos, avatars) as the colour source, restrained glass on *chrome* (navigation, sheets, composer).
**Don't:** neon glows, rainbow gradients, glass on every surface, decorative motion, dense icon toolbars, "AI-sparkle" aesthetics.

## 2. Typography

| Role | Proposal | Rationale |
|---|---|---|
| UI typeface | **Inter** (SIL OFL), bundled, variable font | Excellent legibility at small sizes, tabular numerals, wide script coverage; consistent across platforms. Alternative for more warmth: *Figtree* (OFL). Final choice OD-12 |
| Fallback | Platform system fonts (SF Pro / Roboto, Noto for scripts not in Inter) | |
| Emoji | Platform emoji | |

Type scale (logical px, scales with OS text size up to 200%):

| Token | Size / line height | Weight | Use |
|---|---|---|---|
| `display` | 32/40 | 600 | Onboarding headings |
| `title-l` | 24/32 | 600 | Screen titles (large) |
| `title-m` | 20/28 | 600 | Section headers, sheet titles |
| `title-s` | 17/24 | 600 | Conversation names |
| `body-l` | 17/24 | 400 | Message text (default) |
| `body-m` | 15/22 | 400 | Previews, settings rows |
| `label` | 13/18 | 500 | Buttons, chips, timestamps |
| `caption` | 12/16 | 400 | Meta, receipts (never below 12) |

## 3. Colour tokens

Semantic tokens only in widgets; raw palette never referenced directly.

| Token | Light | Dark | Notes |
|---|---|---|---|
| `bg.canvas` | `#F4F6F8` | `#0B0F14` | App background (with subtle blurred ambient image layer optional) |
| `bg.surface` | `#FFFFFF` | `#151B22` | Opaque cards, list background |
| `glass.fill` | `#FFFFFF` @ 72% | `#1A222B` @ 68% | Frosted chrome |
| `glass.stroke` | `#FFFFFF` @ 60% (inner) + `#0B0F14` @ 6% (outer) | `#FFFFFF` @ 10% | Hairline edges define glass |
| `text.primary` | `#111820` | `#E9EEF2` | |
| `text.secondary` | `#56616B` | `#9AA6B1` | |
| `accent` ("Lagoon") | `#0B7470` | `#5CC8BE` | Brand, primary actions, links |
| `on.accent` | `#FFFFFF` | `#06201E` | Text on accent |
| `bubble.out` | `#0B7470` | `#1F5C58` | Outgoing message bubble |
| `on.bubble.out` | `#FFFFFF` | `#EAF6F5` | |
| `bubble.in` | `#FFFFFF` | `#1E262F` | Incoming bubble |
| `danger` | `#B3261E` | `#FF8A80` | Destructive, errors |
| `warning` | `#8A5A00` | `#F2C46D` | "Not end-to-end encrypted" labels |
| `success` | `#1E7A3C` | `#7FD69A` | |
| `focus.ring` | `#0B7470` | `#5CC8BE` | 2 px, always visible on keyboard/switch access |

Contrast requirements (checked): body text ≥ 4.5:1, large text/icons ≥ 3:1, against the **opaque fallback** of every glass surface (we never rely on what is behind the glass for legibility).

## 4. Elevation, shape, spacing

- Spacing scale: 4, 8, 12, 16, 20, 24, 32, 40 (4-pt grid).
- Radii: 8 (chips), 12 (inputs), 18 (bubbles, with 6 on the tail corner), 24 (sheets/cards), full (avatars, FAB).
- Elevation is expressed by **blur + tint + hairline stroke**, not heavy shadows: level 0 (canvas), 1 (opaque surface), 2 (glass chrome: nav bar, composer), 3 (sheets/dialogs: stronger blur + scrim).

## 5. Frosted-glass surfaces

| Level | Sigma (blur) | Fill | Where |
|---|---|---|---|
| G1 | 20 | `glass.fill` | Top app bar, bottom navigation, chat composer |
| G2 | 30 | `glass.fill` + 4% more opacity | Bottom sheets, menus, call controls |
| G3 | — (no blur) | opaque | List cells, message bubbles, cards inside scroll views |

**Performance rules (C-11):**
1. Maximum **two simultaneous `BackdropFilter`s** on screen; never inside list items.
2. Wrap each blurred region in a `RepaintBoundary`; prefer `BackdropGroup`/shared backdrop where Flutter supports it on the pinned version.
3. Measure on reference low-end Android (Spike S-3); if frame time > 12 ms, degrade to **tinted opaque** surfaces (same tokens, alpha 96%) automatically.
4. **Reduce transparency** (iOS setting) / Pingo accessibility toggle ⇒ opaque surfaces everywhere.
5. Battery saver ⇒ opaque surfaces.

## 6. Navigation

- Bottom navigation (glass G1), 4 destinations: **Chats · Stories · Communities · Calls**. Settings/profile via avatar in the Chats top bar.
- Chat screen: glass top bar (avatar, name, call buttons), message list (opaque bubbles over canvas), glass composer.
- Sheets for secondary flows (attachments, reactions, story audience). Full-screen for camera, story viewer, calls.
- Tablet/large screens (≥ 840 dp): two-pane list/detail; navigation rail instead of bottom bar.

## 7. Components (initial inventory)

Built in Phase 1–2 with golden tests; each documented with states (default, pressed, focused, disabled, loading, error):

`GlassBar`, `GlassSheet`, `Avatar` (+ story ring, presence dot), `ConversationTile`, `MessageBubble` (text, media, voice, document, reply quote, reactions row, edited label, status ticks, "unable to decrypt"), `Composer` (text, attach, voice record with slide-to-cancel, offline banner), `EncryptionBadge` (E2EE / Not E2EE — always text + icon, never colour alone), `ReactionPicker`, `StoryRing`, `StoryViewer`, `CommunityHeader`, `ChannelTile`, `CallControls`, `PrimaryButton`, `SecondaryButton`, `TextField`, `Toggle`, `ListRow`, `Banner` (offline/syncing/errors), `EmptyState`, `SafetyNumberView`.

**Iconography:** one outline icon family (2 px stroke at 24 px, rounded joins), filled variants only for selected nav state. Candidate: Lucide (ISC) or Phosphor (MIT) — pick one, never mix. All icons carry semantic labels.

## 8. Accessibility

- WCAG 2.2 AA targets (NFR-11); minimum touch target 48×48 dp.
- Dynamic type to 200%: bubbles reflow; bars grow; no truncation of the primary line without an accessible full label.
- Screen readers: message bubbles read "*Sender*, *message*, *time*, *status*"; reactions summarised; custom actions for reply/react/delete.
- Never encode meaning by colour alone (receipt ticks also differ by shape/label).
- Reduced motion ⇒ cross-fades only; reduced transparency ⇒ opaque.
- Captions/transcripts: voice-note transcription is on-device only and is a v1.x candidate.

## 9. Responsive layouts

Breakpoints (Material window classes): compact < 600 dp (phones), medium 600–839 (large phones/fold, small tablets: single pane, wider bubbles max 560 dp), expanded ≥ 840 (two-pane). Landscape phone: composer stays docked; story viewer letterboxes.

## 10. Motion guidelines

| Token | Duration | Curve | Use |
|---|---|---|---|
| `motion.fast` | 120 ms | standard (0.2, 0, 0, 1) | Press, toggle |
| `motion.base` | 220 ms | standard | Bubble insert, sheet content |
| `motion.slow` | 320 ms | emphasized decelerate | Sheet open, screen transitions |

Rules: motion explains state change (message sent, sheet appears) — never decoration; no looping animations except recording/typing indicators; animate opacity/transform only (no animated blur radius on low-end devices).

## 12. Chat personalisation (Phase 5, ADR-025)

- **Layers:** global appearance (system/light/dark) → optional per-conversation theme (light + dark variants) → wallpaper. Each layer is independent; removing a conversation theme falls back to the global one.
- **Wallpapers:** generated solids, subtle gradients (two adjacent hues, ≤ 15 % lightness difference) and minimal patterns (≤ 8 % opacity); curated photos (nature, abstract) in light and dark sets; custom photo with pan/zoom crop preview. No neon, no saturated multi-stop gradients.
- **Readability guard:** wallpapers always get a scrim (dim in dark mode, light veil in light mode, adjustable 0–60 %, default chosen to reach contrast); date chips and system rows sit on glass chips; bubble text colour computed for ≥ 4.5:1; custom colours restricted to the vetted palette or rejected with an explanation. Reduce-transparency/high-contrast settings disable decorative wallpaper effects.
- **Status/stories surfaces** use the same glass bars and motion tokens; the viewer uses full-bleed media with a top scrim for controls; "Not end-to-end encrypted" badges on public statuses and public channels follow `EncryptionBadge`.

## 11. Not in Phase 0

No screens, mock-ups or widgets are produced in Phase 0 by design. Phase 1 delivers: tokens as code, theme switching, `GlassBar`/`GlassSheet` prototypes measured in Spike S-3, onboarding screens.
