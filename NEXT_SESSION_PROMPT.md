Continue Pingo release 1.4.0. Be quick and brief; I'm usage-limited.

Repo: github.com/Siphiwe-Khumalo/Lumenlabscreatives, branch `pingo-wip` (work in progress).
Live app deploys from branch `pingo` (Render, https://pingo-uk23.onrender.com, Supabase DB + storage).
Never touch any other branch of that repo. Read CLAUDE.md first.

ALREADY DONE (on `pingo-wip`, all tests passing):
- Group calls: mesh WebRTC, up to 8 people, join late, leaving doesn't end it for others
  (server/internal/calls, apps/mobile/lib/features/calls/*).
- Group invite links: admins share/reset/turn off; "Join with a link" on the New group screen;
  web page /g/{code} (server/internal/conversations/invites.go, lib/features/groups/invite_link.dart).
- Pip, the AI assistant (Claude API, official Go SDK): server/internal/ai; app lib/features/ai/pip_screen.dart,
  pinned at top of Chats. Env: ANTHROPIC_API_KEY (secret, set in Render by me), PINGO_AI_MODEL
  (default claude-opus-5-5), PINGO_AI_DAILY_LIMIT (default 50). Chats with Pip are kept only on the phone.
- Recent calls: "Calls" chip in Chats (lib/features/calls/recent_calls.dart).
- Migration 00014_groups_ai_calls.sql. share_plus added.
- Tests passed: Go `go test ./...` (needs tools/dev-postgres.sh start and
  PINGO_TEST_DATABASE_URL=postgres://pingo:pingo_dev_password@127.0.0.1:5432/pingo?sslmode=disable),
  flutter test (43), browser E2E tools/e2e/group_e2e.cjs PASS.

TO DO NOW:
1. Bump apps/mobile/pubspec.yaml to 1.4.0+8.
2. Build the signed APK. The release keystore is NOT in git: if apps/mobile/android/key.properties
   and the .jks are missing, STOP and tell me. The APK must be signed with the same key as 1.3.0
   (cert SHA-256 starts b1a84a3c), or in-app updates break.
   Build command: flutter build apk --release --target-platform android-arm64 --split-debug-info=build/symbols
   --obfuscate --dart-define=PINGO_API_URL=https://pingo-uk23.onrender.com
3. Build the web app with --dart-define=PINGO_API_URL=same-origin into deploy/render/web.
4. In deploy/render/downloads: `git rm` pingo-1.3.0+7.apk and pingo-1.3.0+7.txt (explicit names, no
   wildcards), add pingo-1.4.0+8.apk plus a short pingo-1.4.0+8.txt of update notes. The APK needs `git add -f`.
5. Commit, push to `pingo` (this deploys).
6. Tell me in short steps: add ANTHROPIC_API_KEY in Render → Environment, then redeploy.

Rules: no fake features; say honestly what's untested. Calls/messages are NOT end-to-end encrypted,
so never claim they are. Never log message contents or keys. No new bottom-nav items.
Not tested on a real phone yet: group calls across different networks (Render has no TURN server).
