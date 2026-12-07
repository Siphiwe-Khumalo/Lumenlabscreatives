#!/usr/bin/env bash
# Builds pingo-deploy.tar.gz: server source + deploy files + web build + Android APK.
#   tools/make-deploy-bundle.sh path/to/pingo-X.Y.Z+B.apk
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
APK=${1:?APK path}
(cd apps/mobile && flutter build web --release --no-web-resources-cdn --dart-define=PINGO_API_URL=same-origin)
STAGE=$(mktemp -d); mkdir -p "$STAGE/pingo/deploy/public/web" "$STAGE/pingo/deploy/public/downloads"
git archive HEAD server deploy docs/RELEASING.md tools/release.sh | tar -x -C "$STAGE/pingo"
cp -r apps/mobile/build/web/. "$STAGE/pingo/deploy/public/web/"
cp "$APK" "$STAGE/pingo/deploy/public/downloads/"
tar -czf "$ROOT/pingo-deploy.tar.gz" -C "$STAGE" pingo
rm -rf "$STAGE"; echo "Wrote pingo-deploy.tar.gz"
