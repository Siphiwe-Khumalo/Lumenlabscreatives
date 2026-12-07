package app

import (
	"net/http"
	"os"
	"path/filepath"
	"strings"
)

// webApp serves the Flutter web build (PINGO_WEB_DIR) at "/", so one HTTPS link gives users the
// installable app and the API on the same origin. Unknown paths fall back to index.html.
// Everything is revalidated on each load (no-cache + Last-Modified), so a redeploy reaches users
// on their next launch — no reinstall.
func webApp(dir string) http.Handler {
	fs := http.FileServer(http.Dir(dir))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			http.NotFound(w, r)
			return
		}
		clean := filepath.Clean("/" + r.URL.Path)
		if strings.HasPrefix(clean, "/v1/") {
			http.NotFound(w, r)
			return
		}
		st, err := os.Stat(filepath.Join(dir, clean))
		serveIndex := err != nil || st.IsDir() // SPA routes and "/"; directories are never listed
		w.Header().Set("Cache-Control", "no-cache")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Referrer-Policy", "no-referrer")
		w.Header().Set("Permissions-Policy", "camera=(self), microphone=(self), geolocation=()")
		if strings.HasSuffix(clean, ".webmanifest") || strings.HasSuffix(clean, "manifest.json") {
			w.Header().Set("Content-Type", "application/manifest+json")
		}
		if serveIndex {
			index := filepath.Join(dir, "index.html")
			if _, err := os.Stat(index); err != nil {
				http.NotFound(w, r)
				return
			}
			http.ServeFile(w, r, index)
			return
		}
		fs.ServeHTTP(w, r)
	})
}
