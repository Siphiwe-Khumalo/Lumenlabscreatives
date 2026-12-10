# Launch week assets

## 1. "Welcome to Pingo" official post

- `welcome-banner.jpg` (1200×700): picture for the in-app post. The app darkens the bottom and writes the title over it.
- `post/title.txt`, `post/body.txt`: the exact title and message.
- `welcome-social.png` (1080×1350): the same post for Instagram, Facebook and WhatsApp Status.
- Regenerate both graphics with `NODE_PATH=$(npm root -g) node render.cjs`.

**To publish:**
1. Open `https://pingo-uk23.onrender.com/admin/announce`.
2. Enter the admin password (`PINGO_ADMIN_TOKEN` from Render).
3. Paste the title and message.
4. Choose `welcome-banner.jpg` as the picture.
5. Set **Button opens** to *New chat* and the label to *Find your people*.
6. Tick **Send a notification to everyone** if you want it pushed, then press Send.

## 2. 30-second intro video

`video/pingo-intro-30s.mp4`: 1920×1080, 30 fps, H.264 High + AAC, −14 LUFS, faststart (streams before it finishes downloading).

`video/pingo-intro-30s-whatsapp.mp4`: the same video at 1280×720 and 6.8 MB, for WhatsApp (which rejects videos over its size limit) and for Pingo ✓ statuses.

| Time | Scene |
|---|---|
| 0–5 s | Johannesburg skyline, then street life: "From our streets…" / "To our people…" |
| 5–10 s | Friends in Durban, kids in Soweto, face-painted performers: "Connection brings us together." |
| 10–19 s | Real app screens: chats, messages, voice & video calls, stories, community boards, themes: "One place. More ways to connect." |
| 19–25 s | Traditional dancers, Orlando Towers, Table Mountain, plus the real welcome post: "Made for South Africans. Built for connection." |
| 25–30 s | Logo pop with ripples: "PINGO 🇿🇦", "Your people. Your moments. Your space.", "Join us." and the download link |

**To rebuild:**
```bash
cd marketing/launch-week/video
python3 music.py music.wav
python3 render.py music.wav pingo-intro-30s.mp4
```
This needs Pillow, numpy and ffmpeg. To refresh the app screens, run
`tools/e2e/launch_shots.cjs` against a local server and copy the `l*.png` files into `video/screens/`.
