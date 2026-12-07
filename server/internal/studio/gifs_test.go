package studio

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// Exercises the GIPHY adapter against a fake API (no real key or network: untested against GIPHY itself).
func TestGiphyAdapter(t *testing.T) {
	var srv *httptest.Server
	srv = httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.URL.Path, "/v1/") && r.URL.Query().Get("api_key") != "k" {
			w.WriteHeader(401)
			return
		}
		switch {
		case r.URL.Path == "/v1/gifs/search" && r.URL.Query().Get("q") == "cat":
			w.Write([]byte(`{"data":[{"id":"abc","title":"Cat","images":{"fixed_width":{"url":"https://x/p.gif","width":"200","height":"150"}}}]}`))
		case r.URL.Path == "/v1/gifs/trending":
			w.Write([]byte(`{"data":[]}`))
		case r.URL.Path == "/v1/gifs/abc":
			w.Write([]byte(`{"data":{"id":"abc","images":{"original":{"url":"` + srv.URL + `/media/abc.gif"}}}}`))
		case strings.HasPrefix(r.URL.Path, "/media/"):
			w.Write([]byte("GIF89a..."))
		default:
			w.WriteHeader(404)
		}
	}))
	defer srv.Close()
	g := &Giphy{Key: "k", BaseURL: srv.URL, Client: srv.Client()}
	res, err := g.Search(context.Background(), "cat", 10)
	if err != nil || len(res) != 1 || res[0].ID != "abc" || res[0].Width != 200 {
		t.Fatalf("search: %v %v", res, err)
	}
	if _, err := g.Search(context.Background(), "", 10); err != nil {
		t.Fatal(err)
	}
	b, err := g.Fetch(context.Background(), "abc")
	if err != nil || string(b) != "GIF89a..." {
		t.Fatalf("fetch: %q %v", b, err)
	}
	if _, err := (&Giphy{Key: "bad", BaseURL: srv.URL, Client: srv.Client()}).Search(context.Background(), "cat", 1); err == nil {
		t.Fatal("bad key not reported")
	}
}
