#!/usr/bin/env python3
"""Pingo download page — Python standard library only.

Serves:
  /                      landing page (Android APK button, iOS link, "open in browser")
  /pingo-latest.apk      the newest APK in ./releases (immutable versioned files also served)
  /app/                  the Flutter web build (optional, if --web points at build/web)
  /releases.json         list of APKs with SHA-256 (also what tools/release.sh registers)

Run behind HTTPS in production (e.g. Caddy/nginx/Cloudflare in front); Android and browsers
should never download apps over plain HTTP.

  python3 tools/download/serve.py --releases ./releases --web apps/mobile/build/web \
      --ios-url https://testflight.apple.com/join/XXXX --port 8000
"""
import argparse, hashlib, html, json, os, re
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

APK_RE = re.compile(r"^pingo-(\d+\.\d+\.\d+)(?:\+(\d+))?\.apk$")


def apks(folder):
    out = []
    for f in os.listdir(folder) if os.path.isdir(folder) else []:
        m = APK_RE.match(f)
        if m:
            p = os.path.join(folder, f)
            h = hashlib.sha256()
            with open(p, "rb") as fh:
                for chunk in iter(lambda: fh.read(1 << 20), b""):
                    h.update(chunk)
            out.append({"file": f, "version": m.group(1), "build": int(m.group(2) or 0),
                        "sha256": h.hexdigest(), "size_bytes": os.path.getsize(p)})
    out.sort(key=lambda r: (tuple(int(x) for x in r["version"].split(".")), r["build"]), reverse=True)
    return out


PAGE = """<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Get Pingo</title>
<style>
:root{color-scheme:light dark;--bg:#f3f2ef;--card:#fff;--fg:#1b1c1e;--muted:#5c6168;--accent:#2f6690}
@media (prefers-color-scheme:dark){:root{--bg:#121315;--card:#1c1d20;--fg:#f2f2f2;--muted:#a3a7ad;--accent:#7fb2d9}}
body{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:var(--bg);color:var(--fg);display:grid;place-items:center;min-height:100vh}
main{width:min(440px,92vw);background:var(--card);border-radius:28px;padding:32px;box-shadow:0 10px 40px #0000001f;text-align:center}
h1{margin:.2em 0 0;font-size:34px}p{color:var(--muted)}
a.btn{display:block;margin:12px 0;padding:14px 18px;border-radius:999px;text-decoration:none;font-weight:700;background:var(--accent);color:#fff}
a.alt{background:transparent;color:var(--accent);border:1.5px solid var(--accent)}
small{display:block;color:var(--muted);word-break:break-all;margin-top:18px}
</style></head><body><main>
<h1>Pingo</h1><p>Private messaging by username. Your phone number stays hidden.</p>
{android}{ios}{web}
<p style="font-size:13px">Android: after downloading, allow “Install unknown apps” for your browser when asked. Future updates install from inside Pingo — no reinstalling.</p>
{sha}
</main></body></html>"""


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *a, releases, web, ios_url, **kw):
        self.releases, self.web, self.ios_url = releases, web, ios_url
        super().__init__(*a, directory=releases, **kw)

    def end_headers(self):
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        super().end_headers()

    def send_bytes(self, body, ctype, code=200):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        rel = apks(self.releases)
        if path in ("/", "/index.html"):
            latest = rel[0] if rel else None
            android = (f'<a class="btn" href="/{html.escape(latest["file"])}" download>Download for Android · v{latest["version"]}</a>'
                       if latest else '<p>Android download coming soon.</p>')
            ios = f'<a class="btn alt" href="{html.escape(self.ios_url)}">Get it on iPhone</a>' if self.ios_url else ""
            web = '<a class="btn alt" href="/app/">Open Pingo in your browser</a>' if self.web else ""
            sha = f'<small>SHA-256 {latest["sha256"]}</small>' if latest else ""
            return self.send_bytes(PAGE.replace("{android}", android).replace("{ios}", ios).replace("{web}", web).replace("{sha}", sha).encode(), "text/html; charset=utf-8")
        if path == "/releases.json":
            return self.send_bytes(json.dumps(rel).encode(), "application/json")
        if path == "/pingo-latest.apk" and rel:
            self.send_response(302)
            self.send_header("Location", "/" + rel[0]["file"])
            self.end_headers()
            return
        if path.startswith("/app") and self.web:
            sub = path[len("/app"):].lstrip("/") or "index.html"
            full = os.path.realpath(os.path.join(self.web, sub))
            if not full.startswith(os.path.realpath(self.web)) or not os.path.isfile(full):
                full = os.path.join(self.web, "index.html")
            ctype = self.guess_type(full)
            with open(full, "rb") as fh:
                return self.send_bytes(fh.read(), ctype)
        if path.endswith(".apk") and APK_RE.match(path.lstrip("/")):
            self.extensions_map[".apk"] = "application/vnd.android.package-archive"
            return super().do_GET()
        self.send_bytes(b"Not found", "text/plain", 404)

    def list_directory(self, path):  # never expose directory listings
        self.send_bytes(b"Not found", "text/plain", 404)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--releases", default="releases")
    ap.add_argument("--web", default="")
    ap.add_argument("--ios-url", default="")
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8000)
    a = ap.parse_args()
    os.makedirs(a.releases, exist_ok=True)
    h = partial(Handler, releases=os.path.abspath(a.releases), web=os.path.abspath(a.web) if a.web else "", ios_url=a.ios_url)
    print(f"Pingo download page on http://{a.host}:{a.port}  (put pingo-X.Y.Z+BUILD.apk files in {a.releases})")
    ThreadingHTTPServer((a.host, a.port), h).serve_forever()


if __name__ == "__main__":
    main()
