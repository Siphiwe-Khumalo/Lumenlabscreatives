package app

import (
	"crypto/sha256"
	"encoding/hex"
	"html/template"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
)

var apkName = regexp.MustCompile(`^pingo-[0-9]+\.[0-9]+\.[0-9]+(\+[0-9]+)?\.apk$`)

type apkInfo struct {
	Name, SHA256 string
	SizeMB       string
	mod          int64
}

// downloads serves the public download page: the Android APK (newest pingo-X.Y.Z+B.apk in dir)
// and instructions for iPhone (the web app at "/" added to the Home Screen).
func downloads(dir, externalURL, externalSHA string) http.Handler {
	var mu sync.Mutex
	cache := map[string]apkInfo{}
	latest := func() (apkInfo, bool) {
		if dir == "" {
			return apkInfo{}, false
		}
		ents, _ := os.ReadDir(dir)
		var list []apkInfo
		for _, e := range ents {
			if e.IsDir() || !apkName.MatchString(e.Name()) {
				continue
			}
			fi, err := e.Info()
			if err != nil {
				continue
			}
			mu.Lock()
			c, ok := cache[e.Name()]
			mu.Unlock()
			if !ok || c.mod != fi.ModTime().UnixNano() {
				f, err := os.Open(filepath.Join(dir, e.Name()))
				if err != nil {
					continue
				}
				h := sha256.New()
				_, _ = io.Copy(h, f)
				f.Close()
				c = apkInfo{Name: e.Name(), SHA256: hex.EncodeToString(h.Sum(nil)), SizeMB: strings.TrimRight(strings.TrimRight(
					strconvF(float64(fi.Size())/1048576), "0"), "."), mod: fi.ModTime().UnixNano()}
				mu.Lock()
				cache[e.Name()] = c
				mu.Unlock()
			}
			list = append(list, c)
		}
		if len(list) == 0 {
			return apkInfo{}, false
		}
		sort.Slice(list, func(i, j int) bool { return list[i].mod > list[j].mod })
		return list[0], true
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Referrer-Policy", "no-referrer")
		name := strings.TrimPrefix(r.URL.Path, "/download/")
		if r.URL.Path != "/download" && r.URL.Path != "/download/" {
			if name == "pingo.apk" {
				if a, ok := latest(); ok {
					http.Redirect(w, r, "/download/"+a.Name, http.StatusFound)
					return
				}
			}
			if !apkName.MatchString(name) {
				http.NotFound(w, r)
				return
			}
			w.Header().Set("Content-Type", "application/vnd.android.package-archive")
			w.Header().Set("Content-Disposition", `attachment; filename="`+name+`"`)
			http.ServeFile(w, r, filepath.Join(dir, name))
			return
		}
		scheme := "https"
		if r.Header.Get("X-Forwarded-Proto") == "" && r.TLS == nil && strings.HasPrefix(r.Host, "localhost") || strings.HasPrefix(r.Host, "127.0.0.1") {
			scheme = "http"
		}
		a, ok := latest()
		apkHref := ""
		if ok {
			apkHref = "/download/" + a.Name
		} else if externalURL != "" {
			a, ok, apkHref = apkInfo{Name: "pingo.apk", SHA256: externalSHA, SizeMB: "~65"}, true, externalURL
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("Cache-Control", "no-cache")
		_ = page.Execute(w, map[string]any{"APK": a, "HasAPK": ok, "Href": apkHref, "Server": scheme + "://" + r.Host})
	})
}

func strconvF(f float64) string {
	s := []byte{}
	n := int(f*10 + 0.5)
	s = append(s, []byte(itoa(n/10))...)
	return string(append(append(s, '.'), byte('0'+n%10)))
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	var b []byte
	for ; n > 0; n /= 10 {
		b = append([]byte{byte('0' + n%10)}, b...)
	}
	return string(b)
}

var page = template.Must(template.New("dl").Parse(`<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Download Pingo</title>
<link rel="icon" href="/favicon.png"><meta name="theme-color" content="#2F6690">
<style>
:root{color-scheme:light dark;--bg:#f3f2ef;--card:#fff;--fg:#1b1c1e;--muted:#5c6168;--accent:#2f6690;--line:#0000001a}
@media (prefers-color-scheme:dark){:root{--bg:#121315;--card:#1c1d20;--fg:#f2f2f2;--muted:#a3a7ad;--accent:#7fb2d9;--line:#ffffff1f}}
*{box-sizing:border-box}body{margin:0;font:16px/1.5 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:var(--bg);color:var(--fg)}
main{max-width:480px;margin:0 auto;padding:28px 18px 48px}
header{text-align:center}header img{width:84px;height:84px;border-radius:20px;box-shadow:0 8px 24px #0000002a}
h1{margin:12px 0 0;font-size:32px}p{color:var(--muted);margin:.4em 0}
section{background:var(--card);border:1px solid var(--line);border-radius:24px;padding:22px;margin-top:18px;box-shadow:0 6px 24px #00000012}
h2{margin:0 0 6px;font-size:20px}
.btn{display:block;text-align:center;margin:14px 0 6px;padding:14px;border-radius:999px;text-decoration:none;font-weight:700;background:var(--accent);color:#fff;border:0;width:100%;font-size:16px;cursor:pointer}
.alt{background:transparent;color:var(--accent);border:1.5px solid var(--accent)}
code{display:block;padding:10px 12px;border-radius:12px;background:var(--bg);word-break:break-all;font-size:15px}
ol{padding-left:20px;margin:8px 0}li{margin:4px 0}small{color:var(--muted);word-break:break-all;display:block;margin-top:8px}
</style></head><body><main>
<header><img src="/icons/Icon-192.png" alt=""><h1>Pingo</h1><p>Private messaging by username. Your phone number stays hidden.</p></header>
<section><h2>Android</h2>
{{if .HasAPK}}<a class="btn" href="{{.Href}}">Download Pingo for Android ({{.APK.SizeMB}} MB)</a>
<ol><li>Open the downloaded file and allow “Install unknown apps” for your browser when asked.</li>
<li>Open Pingo and paste this server address:</li></ol>
<code id="srv">{{.Server}}</code><button class="btn alt" onclick="navigator.clipboard.writeText(document.getElementById('srv').textContent).then(()=>this.textContent='Copied ✓')">Copy server address</button>
<small>Updates install from inside Pingo — no reinstalling. SHA-256: {{.APK.SHA256}}</small>
{{else}}<p>The Android download is coming soon.</p>{{end}}</section>
<section><h2>iPhone</h2><p>The iPhone app isn’t on the App Store yet. Until then, use Pingo from Safari:</p>
<ol><li>Open Pingo below <b>in Safari</b>.</li><li>Tap the Share button, then “Add to Home Screen”.</li><li>Open Pingo from your Home Screen.</li></ol>
<a class="btn alt" href="/">Open Pingo</a></section>
</main></body></html>`))
