# Pingo campaign 2026–2027: ten posters

Each `poster-NN-*/` folder holds:
- `poster.html`: the editable source (HTML/CSS, using `_shared/campaign.css`)
- `poster.png`: 1080×1350 (4:5) for Instagram, Facebook, TikTok photo posts and WhatsApp groups
- `poster-status.png`: 1080×1920 (9:16) for WhatsApp Status and Stories

Re-export after editing: `NODE_PATH=$(npm root -g) node render.cjs` (or name folders to export only those).

## Design system
- **Colours:** from the app's tokens: Pingo blue `#2F6690`, sky `#9CC4E4`, canvas `#F3F5FA`, midnight `#1C2240`, ink `#1B1C1E`. Warm accents used sparingly: sun `#F2C46D` and ember `#D9822B` (the app's unread dot).
- **Type:** Inter Display Black for headlines (tight tracking), Inter for body, JetBrains Mono for small labels, Charter serif only for the founder story.
- **Logo:** the official app icon (`_shared/icon.png`) with the "Pingo" wordmark, top left on every poster.
- **Product:** only real screenshots of the current app (`_shared/screens`, captured by `tools/e2e/campaign_shots.cjs`). Features named are ones the app has today: chats and groups, voice and video calls, stories, communities and boards, voice notes, themes, username sign-up.

## The ten concepts
| # | Headline | Concept |
|---|---|---|
| 01 | Meet Pingo. | Colour block; the app icon is the full stop; real chat list |
| 02 | Your people. Your conversations. Your Pingo. | Editorial portrait; the slogan arrives as a three-message chat |
| 03 | A new way to stay connected. | Swiss grid: Soweto, Camps Bay, Durban |
| 04 | More than just a conversation. | Product: chat, call and story screens, real feature list |
| 05 | Good conversations bring people together. | The table in the photo and the group on the phone are the same moment |
| 06 | There’s room for another conversation. | Conceptual: a home screen with one empty slot and Pingo dropping in |
| 07 | Don’t come alone. Bring your people. | Night photo plus a ticket that admits "you + your people" |
| 08 | From Mzansi, for the conversations that connect us. | Joburg in a Pingo-blue duotone, giant outlined "Mzansi", coordinates, no flags |
| 09 | One idea. A whole new conversation. | Editorial founder page. Facts only: founded by Siphiwe Khumalo, est. 2026 |
| 10 | Your next conversation starts here. | "Heita!" hello, three steps, download link and how to install on Android and iPhone |

## Suggested captions
- 01: `Meet Pingo 👋 Chat by username, your number stays private. pingo-uk23.onrender.com/download`
- 07: `Don't come alone 🎟️ Send this to your people. pingo-uk23.onrender.com/download`
- 10: `Your next conversation starts here. Free on Android & iPhone 👉 pingo-uk23.onrender.com/download`

## Photo credits (Unsplash License, free)
| File | Photographer | Where (as stated on Unsplash) |
|---|---|---|
| `sg_smile.jpg`, `soweto_pose.jpg`, `sg_night.jpg`, `soweto_peace.jpg` | Soweto Graphics | Soweto (photographer's location) |
| `minibuses.jpg` | Asher Pardey | Camps Bay, Cape Town |
| `durban_run.jpg` | Sweet Life | Durban |
| `sweetlife_table.jpg` | Sweet Life | Johannesburg |
| `jhb_golden.jpg` | Simon Hurry | Johannesburg |
| `jhb_sunset.jpg` | Steffen Lemmerzahl | Johannesburg |
