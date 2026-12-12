# Pingo: 30-day TikTok campaign (12 Dec 2026 – 10 Jan 2027)

60 finished 1080×1920 posters: 2 a day, morning and evening.

| What | Where |
|---|---|
| Posters | `December_2026/DD_December/Post_01_Morning.png`, `Post_02_Evening.png` · `January_2027/DD_January/…` |
| Captions, CTAs and hashtags (copy-paste) | `Captions/All_60_Captions.md` |
| Schedule with times, a "Posted?" column and the category mix | `Campaign_Schedule/30_Day_Publication_Schedule.xlsx` |
| All 60 on one page | `Campaign_Preview/All_60_Posters_Contact_Sheet.png` |

**How to post:** upload the PNG as a TikTok photo post and paste the caption block. Put the download link in your bio: https://pingo-uk23.onrender.com/download

**Layout:** key content sits between y≈170 and y≈1400, clear of the right-hand buttons. The bottom zone, which TikTok's caption covers, carries only a faded date stamp.

**Mix:** Satire 14 · Product 12 · Educational 12 · Brand & community 8 · Lifestyle 8 · Festive 6.

**Feature check:** every feature named exists in the app today:
- username chat
- groups
- voice notes and calls
- stories
- Day Ones
- Drop later
- long-press pin, mute and mark unread
- chat lock (phones)
- App lock
- Two-step sign-in
- read receipts toggle
- Appearance
- Pip
- polls
- reactions, replies, edit and delete
- view once
- offline sending (Android)
- Waves
- Reads from Pingo

No post claims encryption, followers or app-store listings.

**Images:**
- Phone screens are real screenshots of Pingo.
- Photos are free-licence South African stock (Unsplash licence), in `_source/photos`.

**Rebuild:** `cd _source && python3 build.py && NODE_PATH=$(npm root -g) node render.cjs && python3 deliverables.py`. Edit copy in `_source/posts.py`.

## Videos (silent)

`Videos/` holds 15 animated versions of the posters: 1080×1920, 30 fps, H.264, 7–11 s each, with **no audio track**. Add your sound on TikTok. Each file is named after its poster's date and slot, so you can post the video in place of the PNG on that day.

Rebuild: `cd _source && python3 build.py && NODE_PATH=$(npm root -g) node video.cjs` (the animation is in `_source/motion.js`).

## WhatsApp versions (with beat)

`Videos_WhatsApp/`: the same 15 videos with an **original amapiano-style beat** (113 BPM, log drum, shakers, Rhodes keys). Each is 0.3–2 MB, well under WhatsApp's 8 MB limit. A two-note Pingo "ping" plays on every chat bubble and notification, and the 2027 countdown has a tick-tock, riser and drop at midnight.

`Music/`: the three beats as 30-second MP3 loops (Ping Pong, Sunset Stoep, Ke December).

The music is synthesised from scratch in `_source/beats.py`. It uses no samples or existing songs, so there are no copyright claims and you can reuse it anywhere.

Rebuild: `node video.cjs && node events.cjs && python3 beats.py` (needs numpy + scipy).
