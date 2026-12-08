package app

import (
	"html/template"
	"net/http"
	"regexp"
)

var inviteCodeRe = regexp.MustCompile(`^[A-Za-z0-9_-]{10,32}$`)

// invitePage serves /g/{code}: a shared group link opened in a browser. It never reveals the
// group's name (anyone could open the link); the app shows it after sign-in.
func invitePage(hasDownload bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		code := r.PathValue("code")
		if !inviteCodeRe.MatchString(code) {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Referrer-Policy", "no-referrer")
		_ = invitePageTpl.Execute(w, map[string]any{"Code": code, "Download": hasDownload})
	}
}

var invitePageTpl = template.Must(template.New("g").Parse(`<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Join a group on Pingo</title>
<link rel="icon" href="/favicon.png"><meta name="theme-color" content="#2F6690"><meta name="robots" content="noindex">
<style>
:root{color-scheme:light dark;--bg:#f3f2ef;--card:#fff;--fg:#1b1c1e;--muted:#5c6168;--accent:#2f6690;--line:#0000001a}
@media (prefers-color-scheme:dark){:root{--bg:#121315;--card:#1c1d20;--fg:#f2f2f2;--muted:#a3a7ad;--accent:#7fb2d9;--line:#ffffff1f}}
*{box-sizing:border-box}body{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:var(--bg);color:var(--fg)}
main{max-width:480px;margin:0 auto;padding:28px 18px 48px}header{text-align:center}
header img{width:84px;height:84px;border-radius:20px}h1{margin:12px 0 0;font-size:28px}p{color:var(--muted);margin:.4em 0}
section{background:var(--card);border:1px solid var(--line);border-radius:24px;padding:22px;margin-top:18px}
.btn{display:block;text-align:center;margin:14px 0 6px;padding:14px;border-radius:999px;text-decoration:none;font-weight:700;background:var(--accent);color:#fff;border:0;width:100%;font-size:16px;cursor:pointer}
.alt{background:transparent;color:var(--accent);border:1.5px solid var(--accent)}ol{padding-left:20px}
</style></head><body><main>
<header><img src="/icons/Icon-192.png" alt=""><h1>You're invited to a group</h1><p>Join it in Pingo.</p></header>
<section><h2>Have Pingo on Android?</h2><ol><li>Tap <b>Copy invite link</b>.</li><li>Open Pingo → Chats → the <b>group</b> button → <b>Join with a link</b>. The link is filled in for you.</li></ol>
<button class="btn" onclick="navigator.clipboard.writeText(location.href).then(()=>this.textContent='Copied ✓')">Copy invite link</button>
{{if .Download}}<a class="btn alt" href="/download">Don't have Pingo? Download it</a>{{end}}</section>
<section><h2>iPhone or computer</h2><a class="btn alt" href="/?join={{.Code}}">Open Pingo in the browser</a></section>
</main></body></html>`))
