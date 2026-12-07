#!/usr/bin/env bash
# Launch Pingo from your own computer for free:
#   database + API + iPhone web app + Android download page, published over HTTPS through a
#   free Cloudflare quick tunnel (no account). Prints the public link to share.
#
#   tools/launch.sh            # first run builds the web app (needs Flutter)
#
# Put the Android APK in ./downloads (e.g. downloads/pingo-1.0.0+1.apk).
# Keep this terminal open: Pingo is online while it runs and your computer is awake.
# Note: the quick-tunnel link changes every time you restart; Android users then paste the
# new address once (Profile → Log out shows the server prompt again after a reinstall-free reset).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p downloads .devdata

if ! command -v cloudflared >/dev/null; then
  echo "Installing cloudflared (free Cloudflare tunnel client) into .devdata/ ..."
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) url=https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 ;;
    Linux-aarch64) url=https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm64 ;;
    Darwin-*) url=https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-darwin-amd64.tgz ;;
    *) echo "Install cloudflared manually: https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/"; exit 1 ;;
  esac
  if [[ $url == *.tgz ]]; then curl -fsSL "$url" | tar -xz -C .devdata; else curl -fsSL -o .devdata/cloudflared "$url"; fi
  chmod +x .devdata/cloudflared
  export PATH="$ROOT/.devdata:$PATH"
fi

tools/dev-postgres.sh start

if [ ! -f apps/mobile/build/web/index.html ]; then
  echo "Building the web app (one time)..."
  (cd apps/mobile && flutter build web --release --dart-define=PINGO_API_URL=same-origin)
fi

export PINGO_WEB_DIR="$ROOT/apps/mobile/build/web"
export PINGO_DOWNLOADS_DIR="$ROOT/downloads"
# Production settings: rate limits on, no developer endpoints, same-origin web app (no CORS needed).
export PINGO_ENV="${PINGO_ENV:-production}"
export PINGO_MEDIA_DIR="${PINGO_MEDIA_DIR:-$ROOT/.devdata/media}"
export PINGO_ALLOWED_ORIGINS="${PINGO_ALLOWED_ORIGINS:-}"
export PINGO_TRUST_PROXY=true   # the tunnel is the only way in
# Temporary launch mode: sign-up without email codes unless a mail provider is configured in .env.
export PINGO_EMAIL_VERIFICATION="${PINGO_EMAIL_VERIFICATION:-deferred}"
export PINGO_MAIL_PROVIDER="${PINGO_MAIL_PROVIDER:-none}"

tools/dev-server.sh > .devdata/server.log 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
for i in $(seq 60); do curl -sf localhost:8080/healthz >/dev/null && break; sleep 1; done
curl -sf localhost:8080/healthz >/dev/null || { echo "Server didn't start; see .devdata/server.log"; exit 1; }

echo "Opening the public tunnel..."
cloudflared tunnel --no-autoupdate --url http://localhost:8080 2>&1 | while read -r line; do
  if [[ $line =~ (https://[a-z0-9-]+\.trycloudflare\.com) ]]; then
    url=${BASH_REMATCH[1]}
    echo
    echo "=============================================================="
    echo "  Pingo is live:"
    echo "    Share this link:   $url/download"
    echo "    iPhone (Safari):   $url   then Share → Add to Home Screen"
    echo "    Android server:    $url   (shown on the download page)"
    echo "=============================================================="
    echo
  fi
done
