// Package push sends content-free wake-up notifications (ADR-013) to devices that aren't
// connected: "New message" / "Incoming call" — no text, names or IDs of people or chats.
package push

import (
	"bytes"
	"context"
	"crypto"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"sync"
	"time"
)

// Message is what a device shows. Kind decides channel/priority: "message" | "call".
type Message struct {
	Kind  string
	Title string
	Body  string
	TTL   time.Duration
	// Private is shown only on the phone (e.g. caller name); sent sealed with the device key,
	// never in plaintext. Devices without a key get nothing of it.
	Private map[string]any
	sealed  string
}

// Sender delivers to one device token. ErrUnregistered means the token is dead (delete it).
type Sender interface {
	Send(ctx context.Context, token string, m Message) error
	Name() string
}

var ErrUnregistered = errors.New("push: token unregistered")

// FCM implements Sender with the Firebase Cloud Messaging HTTP v1 API, authenticated with a
// service-account key (OAuth2 JWT bearer flow, RS256), using only the standard library.
type FCM struct {
	projectID, email, tokenURI string
	key                        *rsa.PrivateKey
	client                     *http.Client
	baseURL                    string // tests

	mu     sync.Mutex
	access string
	expiry time.Time
}

type serviceAccount struct {
	ProjectID   string `json:"project_id"`
	ClientEmail string `json:"client_email"`
	PrivateKey  string `json:"private_key"`
	TokenURI    string `json:"token_uri"`
}

// NewFCM parses a service-account JSON (raw, or base64 of it).
func NewFCM(credentials string) (*FCM, error) {
	raw := []byte(strings.TrimSpace(credentials))
	if len(raw) > 0 && raw[0] != '{' {
		if dec, err := base64.StdEncoding.DecodeString(string(raw)); err == nil {
			raw = dec
		}
	}
	var sa serviceAccount
	if err := json.Unmarshal(raw, &sa); err != nil || sa.ProjectID == "" || sa.ClientEmail == "" || sa.PrivateKey == "" {
		return nil, errors.New("push: invalid FCM service-account JSON")
	}
	block, _ := pem.Decode([]byte(sa.PrivateKey))
	if block == nil {
		return nil, errors.New("push: invalid private key")
	}
	k, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	if err != nil {
		return nil, fmt.Errorf("push: %w", err)
	}
	rk, ok := k.(*rsa.PrivateKey)
	if !ok {
		return nil, errors.New("push: service-account key is not RSA")
	}
	if sa.TokenURI == "" {
		sa.TokenURI = "https://oauth2.googleapis.com/token"
	}
	return &FCM{projectID: sa.ProjectID, email: sa.ClientEmail, tokenURI: sa.TokenURI, key: rk,
		client: &http.Client{Timeout: 15 * time.Second}, baseURL: "https://fcm.googleapis.com"}, nil
}

func (f *FCM) Name() string { return "fcm" }

func b64(b []byte) string { return base64.RawURLEncoding.EncodeToString(b) }

func (f *FCM) token(ctx context.Context) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.access != "" && time.Until(f.expiry) > time.Minute {
		return f.access, nil
	}
	now := time.Now()
	hdr, _ := json.Marshal(map[string]string{"alg": "RS256", "typ": "JWT"})
	claims, _ := json.Marshal(map[string]any{"iss": f.email, "scope": "https://www.googleapis.com/auth/firebase.messaging",
		"aud": f.tokenURI, "iat": now.Unix(), "exp": now.Add(time.Hour).Unix()})
	unsigned := b64(hdr) + "." + b64(claims)
	sum := sha256.Sum256([]byte(unsigned))
	sig, err := rsa.SignPKCS1v15(nil, f.key, crypto.SHA256, sum[:])
	if err != nil {
		return "", err
	}
	form := "grant_type=" + "urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer" + "&assertion=" + unsigned + "." + b64(sig)
	req, _ := http.NewRequestWithContext(ctx, http.MethodPost, f.tokenURI, strings.NewReader(form))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	res, err := f.client.Do(req)
	if err != nil {
		return "", err
	}
	defer res.Body.Close()
	var out struct {
		AccessToken string `json:"access_token"`
		ExpiresIn   int    `json:"expires_in"`
	}
	if res.StatusCode != 200 || json.NewDecoder(io.LimitReader(res.Body, 1<<16)).Decode(&out) != nil || out.AccessToken == "" {
		return "", fmt.Errorf("push: oauth status %d", res.StatusCode)
	}
	f.access, f.expiry = out.AccessToken, now.Add(time.Duration(out.ExpiresIn)*time.Second)
	return f.access, nil
}

func (f *FCM) Send(ctx context.Context, token string, m Message) error {
	at, err := f.token(ctx)
	if err != nil {
		return err
	}
	ttl := m.TTL
	if ttl <= 0 {
		ttl = 24 * time.Hour
	}
	channel := "messages"
	if m.Kind == "call" {
		channel = "calls"
	}
	android := map[string]any{
		"priority":     "HIGH",
		"ttl":          fmt.Sprintf("%ds", int(ttl.Seconds())),
		"collapse_key": m.Kind,
	}
	msg := map[string]any{
		"token": token,
		"data":  pushData(m), // no plaintext content or identifiers
		"apns":  map[string]any{"headers": map[string]string{"apns-priority": "10", "apns-collapse-id": m.Kind}},
	}
	if m.Kind == "test" || m.Kind == "announcement" || (m.Kind == "message" && m.sealed == "") {
		// Phones without a notification key (older app) get a plain system notification;
		// others get data only and show the sealed sender name themselves.
		// Shown by the system even when Pingo is closed.
		msg["notification"] = map[string]string{"title": m.Title, "body": m.Body}
		android["notification"] = map[string]any{"channel_id": channel, "tag": m.Kind, "sound": "default"}
	}
	// "call" / "call_end" are data-only: the app shows its own full-screen ringing screen.
	msg["android"] = android
	body := map[string]any{"message": msg}
	b, _ := json.Marshal(body)
	req, _ := http.NewRequestWithContext(ctx, http.MethodPost, f.baseURL+"/v1/projects/"+f.projectID+"/messages:send", bytes.NewReader(b))
	req.Header.Set("Authorization", "Bearer "+at)
	req.Header.Set("Content-Type", "application/json")
	res, err := f.client.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode == 404 || res.StatusCode == 400 {
		data, _ := io.ReadAll(io.LimitReader(res.Body, 1<<14))
		if bytes.Contains(data, []byte("UNREGISTERED")) || bytes.Contains(data, []byte("registration-token-not-registered")) ||
			(res.StatusCode == 400 && bytes.Contains(data, []byte("INVALID_ARGUMENT")) && bytes.Contains(data, []byte("token"))) {
			return ErrUnregistered
		}
	}
	if res.StatusCode >= 300 {
		return fmt.Errorf("push: fcm status %d", res.StatusCode)
	}
	return nil
}

func pushData(m Message) map[string]string {
	d := map[string]string{"kind": m.Kind}
	if m.sealed != "" {
		d["p"] = m.sealed // ciphertext only the device can open
	}
	return d
}

// DataForTest exposes the data block a device receives (tests only).
func DataForTest(m Message) map[string]string { return pushData(m) }
