package studio

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"time"
)

// GIFProvider searches an external GIF library. Optional: nil when no API key is configured.
// Tenor's public API was shut down on 2026-06-30, so GIPHY is the only adapter.
type GIFProvider interface {
	Name() string
	Search(ctx context.Context, query string, limit int) ([]ExternalGIF, error) // query "" = trending
	Fetch(ctx context.Context, id string) ([]byte, error)                       // the GIF bytes, for importing
}

// ExternalGIF is a search result (URLs point at the provider's CDN).
type ExternalGIF struct {
	ID         string `json:"id"`
	Title      string `json:"title"`
	PreviewURL string `json:"preview_url"`
	Width      int    `json:"width"`
	Height     int    `json:"height"`
}

// Giphy implements GIFProvider against api.giphy.com (requires "Powered by GIPHY" attribution
// in the client; beta keys are limited to 100 calls/hour).
type Giphy struct {
	Key     string
	BaseURL string // default https://api.giphy.com
	Client  *http.Client
}

func (g *Giphy) Name() string { return "GIPHY" }

func (g *Giphy) base() string {
	if g.BaseURL != "" {
		return g.BaseURL
	}
	return "https://api.giphy.com"
}

type giphyImg struct {
	URL    string `json:"url"`
	Width  string `json:"width"`
	Height string `json:"height"`
}
type giphyItem struct {
	ID     string `json:"id"`
	Title  string `json:"title"`
	Images struct {
		FixedWidth giphyImg `json:"fixed_width"`
		Original   giphyImg `json:"original"`
	} `json:"images"`
}

func (g *Giphy) get(ctx context.Context, path string, q url.Values, v any) error {
	q.Set("api_key", g.Key)
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, g.base()+path+"?"+q.Encode(), nil)
	c := g.Client
	if c == nil {
		c = &http.Client{Timeout: 10 * time.Second}
	}
	res, err := c.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return fmt.Errorf("giphy: status %d", res.StatusCode)
	}
	return json.NewDecoder(io.LimitReader(res.Body, 4<<20)).Decode(v)
}

func atoi(s string) int { n := 0; fmt.Sscan(s, &n); return n }

func (g *Giphy) Search(ctx context.Context, query string, limit int) ([]ExternalGIF, error) {
	var out struct{ Data []giphyItem }
	q := url.Values{"limit": {fmt.Sprint(limit)}, "rating": {"pg"}}
	path := "/v1/gifs/trending"
	if query != "" {
		path = "/v1/gifs/search"
		q.Set("q", query)
	}
	if err := g.get(ctx, path, q, &out); err != nil {
		return nil, err
	}
	res := make([]ExternalGIF, 0, len(out.Data))
	for _, d := range out.Data {
		im := d.Images.FixedWidth
		res = append(res, ExternalGIF{ID: d.ID, Title: d.Title, PreviewURL: im.URL, Width: atoi(im.Width), Height: atoi(im.Height)})
	}
	return res, nil
}

func (g *Giphy) Fetch(ctx context.Context, id string) ([]byte, error) {
	var out struct{ Data giphyItem }
	if err := g.get(ctx, "/v1/gifs/"+url.PathEscape(id), url.Values{}, &out); err != nil {
		return nil, err
	}
	u, err := url.Parse(out.Data.Images.Original.URL)
	if err != nil || u.Scheme != "https" {
		return nil, fmt.Errorf("giphy: bad media url")
	}
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	c := g.Client
	if c == nil {
		c = &http.Client{Timeout: 20 * time.Second}
	}
	res, err := c.Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return nil, fmt.Errorf("giphy: media status %d", res.StatusCode)
	}
	return io.ReadAll(io.LimitReader(res.Body, 8<<20))
}
