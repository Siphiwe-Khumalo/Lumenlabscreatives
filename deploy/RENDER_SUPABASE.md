# Free hosting: Render (server) + Supabase (database + media)

Cost: $0, no card. Limits (read first):
- **Render free sleeps after ~15 min without traffic.** The next visitor waits ~30–60 s while it
  wakes; while awake, messaging is real-time over WebSockets. Free instances get 750 h/month
  (enough for one service) and 512 MB RAM.
- **No TURN relay on Render** (no UDP). Calls use public STUN: they work on most Wi-Fi, but can
  fail between some mobile networks. A TURN server needs an always-on VM (see deploy/README.md).
- **Supabase free:** 500 MB database, 1 GB file storage; projects pause after 7 days with no
  activity (restore from the dashboard). No automatic backups on free — export regularly.
- Moving later to an always-on server: `pg_dump` from Supabase + copy the bucket, then restore.

## 1. Supabase (database + storage)
1. supabase.com → **New project** (pick a region near your users; save the database password).
2. **Connect** (top bar) → **Session pooler** → copy the URI (IPv4; Render can't use the direct
   IPv6 host). Replace `[YOUR-PASSWORD]`, add `?sslmode=require` if not present.
3. **Storage → New bucket** → name `pingo-media`, **Private** (do not make it public).
4. **Storage → S3 Configuration** (Settings): enable S3 connection; copy the **Endpoint** and
   **Region**; **New access key** → copy the access key ID and secret.

## 2. Render (server)
1. Put this repository on GitHub (private is fine).
2. render.com → **New → Blueprint** → choose the repo → it reads `render.yaml`.
3. Fill the secret values: `PINGO_DATABASE_URL`, `PINGO_S3_ENDPOINT`, `PINGO_S3_REGION`,
   `PINGO_S3_ACCESS_KEY`, `PINGO_S3_SECRET_KEY` (and `PINGO_ANDROID_APK_URL` once the APK is
   uploaded, e.g. to a GitHub release).
4. Deploy. Your app is at `https://pingo-XXXX.onrender.com` (download page: `/download`).
   Migrations run automatically on start.

## 3. Android APK
Upload `pingo-X.Y.Z+B.apk` as a GitHub release asset; set `PINGO_ANDROID_APK_URL` to its URL and
`PINGO_ANDROID_APK_SHA256` to `sha256sum` of the file. Rebuild the app pointing at your Render URL:
`flutter build apk --release --target-platform android-arm64 --dart-define=PINGO_API_URL=https://pingo-XXXX.onrender.com`
(or keep the "ask" build: users paste the address shown on the download page).

## Security notes
- The bucket stays private; every download is authorised by the API.
- Secrets live only in Render's environment settings. `PINGO_PASSWORD_PEPPER` must never change
  (passwords would stop verifying).
