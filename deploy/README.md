# Deploying Pingo to the cloud (always on — your PC can be off)

One small Linux server runs everything: HTTPS (Caddy), API + realtime + call signalling (pingod),
PostgreSQL, TURN relay for calls, and nightly backups. Docker restarts everything after crashes or
reboots.

## Hosting options (no sleeping services)
| Option | Cost | Notes |
|---|---|---|
| **Oracle Cloud Always Free** (Ampere ARM VM, up to 4 CPU / 24 GB) | $0 | Card needed only for identity verification (small temporary hold, not charged on Always Free). Idle VMs on non-upgraded accounts may be reclaimed — see below. Recommended. |
| **Azure for Students** | $0 (USD 100 credit) | No card; needs a student email. Credit runs out eventually. |
| Hetzner / DigitalOcean smallest VPS | ~USD 4–6/month | Most predictable. |
| Render / Koyeb free tiers | $0 | **Not suitable:** services sleep when idle (WebSockets drop, delayed messages) and free databases expire. |

## First deploy (≈15 minutes)
1. Create an **Ubuntu 22.04/24.04** VM. In the cloud console open inbound **TCP 80, 443** and
   **UDP 443, TCP+UDP 3478, UDP 49160-49200** (Oracle: VCN → Security List).
2. Copy the bundle to the server and unpack it:
   `scp pingo-deploy.tar.gz ubuntu@SERVER_IP:` then `ssh ubuntu@SERVER_IP` and `tar -xzf pingo-deploy.tar.gz && cd pingo`
3. `sudo bash deploy/setup.sh` (or `sudo bash deploy/setup.sh pingo.example.com` if you own a domain
   pointing at the server). Without a domain it uses `<ip>.sslip.io` with a real HTTPS certificate.
4. It prints your permanent links: `https://…/download` (share this) and `https://…` (iPhone web app).

Secrets are generated into `deploy/.env.production` (chmod 600). Back it up offline with your
Android signing key. Never commit it.

## Operating
- Health: `https://DOMAIN/healthz`; `docker compose -f deploy/docker-compose.yml ps` shows health.
- Logs: `docker compose -f deploy/docker-compose.yml logs -f pingod` (rotated: 5×10 MB per service;
  pingod never logs message content, tokens or passwords).
- Backups: `deploy/backups/` — database dump + media archive daily, 14 days kept. Copy them off the
  server regularly (e.g. `scp` to your PC or a free cloud drive); a backup on the same disk does not
  survive losing the server.
- Restore: `sudo bash deploy/restore.sh deploy/backups/pingo-….dump deploy/backups/media-….tgz`
- Update server/web: replace the files, then `sudo bash deploy/update.sh` (takes a pre-update DB
  dump; migrations are additive and run automatically).
- New Android version: put `pingo-X.Y.Z+B.apk` in `deploy/public/downloads/` and register it with
  `tools/release.sh` (see docs/RELEASING.md) so installed apps offer the update.

## What runs where
- WebSockets: `wss://DOMAIN/v1/ws` through Caddy (HTTP/1.1 upgrade, no timeouts on idle sockets).
- Calls: signalling over the API/WebSocket; media peer-to-peer, or relayed by coturn on 3478 with
  short-lived credentials (`PINGO_TURN_SECRET`).
- Media: Docker volume `media` (persistent across restarts/updates). For more storage later, attach a
  block volume (Oracle Always Free includes 200 GB total).

## Oracle Always Free: staying free and online
- Free (non-upgraded) accounts can have **idle** VMs reclaimed (roughly: CPU, network and memory all
  under 20% for 7 days). A new, quiet Pingo server can look idle.
- Reliable fix: upgrade the account to **Pay As You Go** (idle reclamation doesn't apply; Always
  Free resources stay $0) and immediately create a **budget alert** (Billing → Budgets, e.g. $1).
  Only create resources labelled "Always Free-eligible".
- Size honestly: 1 OCPU / 6 GB is plenty for Pingo's first users.
- Do **not** generate artificial load to dodge the policy.
- Copy backups off the server: `scp -r ubuntu@SERVER_IP:pingo/deploy/backups ./pingo-backups`
  (run weekly from your PC), so a reclaimed or broken server can be restored elsewhere.

## Limits to know
- Single server = single point of failure; daily backups, no automatic failover.
- `sslip.io` hostnames depend on that free DNS service; a domain (≈ USD 10/yr) is more robust.
- Email codes are off (deferred mode) until a mail provider is configured.
