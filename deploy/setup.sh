#!/usr/bin/env bash
# One-time setup on a fresh Ubuntu 22.04/24.04 server (Oracle Always Free, Azure, any VPS).
# Run from the unpacked Pingo folder:   sudo bash deploy/setup.sh [your-domain]
# Without a domain, a free <ip>.sslip.io hostname is used (HTTPS via Let's Encrypt still works).
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v docker >/dev/null; then
  echo "Installing Docker…"
  curl -fsSL https://get.docker.com | sh
fi

IP=$(curl -fsS https://api.ipify.org || curl -fsS https://ifconfig.me)
DOMAIN=${1:-$(echo "$IP" | tr . -).sslip.io}

# Open the firewall (Oracle images ship with strict iptables rules; also open the same ports in
# the cloud console's security list / network security group).
if command -v iptables >/dev/null; then
  for p in 80 443; do iptables -C INPUT -p tcp --dport $p -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp --dport $p -j ACCEPT; done
  iptables -C INPUT -p udp --dport 443 -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p udp --dport 443 -j ACCEPT
  for proto in tcp udp; do iptables -C INPUT -p $proto --dport 3478 -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p $proto --dport 3478 -j ACCEPT; done
  iptables -C INPUT -p udp --dport 49160:49200 -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p udp --dport 49160:49200 -j ACCEPT
  command -v netfilter-persistent >/dev/null && netfilter-persistent save || true
fi

if [ ! -f .env.production ]; then
  rnd() { head -c "$1" /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c "$2"; }
  cat > .env.production <<ENV
# Generated $(date -u +%F). Secrets: keep this file private (chmod 600), back it up offline.
PINGO_DOMAIN=$DOMAIN
POSTGRES_PASSWORD=$(rnd 48 40)
PINGO_PASSWORD_PEPPER=$(head -c 32 /dev/urandom | base64)
PINGO_ADMIN_TOKEN=$(rnd 64 48)
PINGO_TURN_SECRET=$(rnd 48 40)
PINGO_STUN_URLS=stun:$DOMAIN:3478
PINGO_TURN_URLS=turn:$DOMAIN:3478?transport=udp,turn:$DOMAIN:3478?transport=tcp
PINGO_ALLOWED_ORIGINS=
# Email: deferred = sign-up without codes (temporary). For real verification set
# PINGO_EMAIL_VERIFICATION=required, PINGO_MAIL_PROVIDER=resend, PINGO_RESEND_API_KEY, PINGO_MAIL_FROM.
PINGO_EMAIL_VERIFICATION=deferred
PINGO_MAIL_PROVIDER=none
# Optional: PINGO_GIPHY_API_KEY=
ENV
  chmod 600 .env.production
fi

mkdir -p public/web public/downloads backups
[ -f public/web/index.html ] || echo "WARNING: public/web is empty — copy the Flutter web build there (see deploy/README.md)."

docker compose --env-file .env.production --profile calls up -d --build
echo "Waiting for HTTPS…"
for i in $(seq 60); do curl -fsS "https://$DOMAIN/healthz" >/dev/null 2>&1 && break; sleep 5; done
echo
echo "Pingo is live:   https://$DOMAIN"
echo "Download page:   https://$DOMAIN/download"
echo "Health:          https://$DOMAIN/healthz"
