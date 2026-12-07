# Releasing Pingo (independent distribution)

Users never reinstall: Android installs a new APK **over** the existing app (same package
`app.pingo.pingo` + same signing key ⇒ all data kept); iOS updates through Apple's channels.
Server data migrations are additive (goose); never drop/rename columns a supported client reads.

## One-time setup
1. **Server:** set `PINGO_ADMIN_TOKEN` (≥ 32 random chars) — enables `/v1/admin/*` (404 otherwise).
2. **Android signing key (never lose it — a different key cannot update existing installs):**
   `keytool -genkey -v -keystore pingo-release.jks -keyalg RSA -keysize 4096 -validity 10000 -alias pingo`
   Keep it (and its passwords) outside the repo + backed up offline. Add a `signingConfigs.release`
   in `android/app/build.gradle.kts` reading `key.properties` (git-ignored); currently release builds
   use the debug key — **must be changed before the first public APK**.
3. **APK hosting:** any HTTPS static host you control (e.g. object storage + CDN). Needs approval/cost.
4. **iOS:** Apple Developer Program (USD 99/yr) → TestFlight (up to 10,000 external testers) or the
   App Store. iOS apps can't replace themselves; Pingo shows the notes and opens the TestFlight /
   App Store link. Ad Hoc (`itms-services://`) is limited to 100 registered devices per type.

## Every release
1. Bump `version: X.Y.Z+BUILD` in `apps/mobile/pubspec.yaml` (BUILD must increase).
2. Android: `flutter build apk --release` → upload `build/app/outputs/flutter-apk/app-release.apk` to
   `https://<host>/pingo-X.Y.Z.apk` (immutable file name).
3. Register it (computes SHA-256, created **unpublished**):
   `PINGO_API=https://api… PINGO_ADMIN_TOKEN=… tools/release.sh android X.Y.Z BUILD build/app/outputs/flutter-apk/app-release.apk https://<host>/pingo-X.Y.Z.apk "What's new" [min_supported] [mandatory]`
4. iOS: upload via Xcode/Transporter → TestFlight; then
   `tools/release.sh ios X.Y.Z BUILD - https://testflight.apple.com/join/<code> "What's new"`
5. Publish: `curl -X PATCH -H "Authorization: Bearer $PINGO_ADMIN_TOKEN" -d '{"published":true}' $PINGO_API/v1/admin/releases/<id>`
   Unpublish the same way to pull a bad release.
6. Force old clients to update: release with `min_supported` = the oldest build still allowed
   (or `mandatory=true`). Clients below it see a blocking "Update required" screen.

## How the app checks
At launch, on resume and every 30 min: `GET /v1/app/update?platform=&build=` → optional banner or
mandatory screen with release notes. Android download: HTTPS only → SHA-256 must match the release
record → system installer (user approves "Install unknown apps" once) → Android verifies the APK
signature matches the installed app. No code is ever loaded outside the normal install path.

## Feature flags (no app release needed)
`curl -X PUT -H "Authorization: Bearer $PINGO_ADMIN_TOKEN" -d '{"enabled":false}' $PINGO_API/v1/admin/flags/calls`
Fields: `enabled`, `platforms` (`["android","ios","web"]`), `rollout_percent` (stable per account),
`min_build`. Keys: `pingo_ai` (off until built), `communities`, `calls`, `studio`, `sticker_creation`,
`gif_creation`, `customisation`, `experimental`. Disabled features are also refused server-side
(503 `feature_disabled`) for calls, Studio and community creation. Apps cache flags; offline they
use the cache, else built-in defaults (unfinished features off). Changes reach apps within ~5 min.

## Launching Pingo AI later
Build the client UI behind `FeatureGate('pingo_ai')` → ship via the update flow (flag stays off) →
deploy the backend → `PUT /v1/admin/flags/pingo_ai {"enabled":true,"rollout_percent":5}` → widen.
