package push

import (
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestFCMSend(t *testing.T) {
	key, _ := rsa.GenerateKey(rand.Reader, 2048)
	der, _ := x509.MarshalPKCS8PrivateKey(key)
	pemKey := string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}))
	var sent []map[string]any
	oauthCalls := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.URL.Path == "/token":
			oauthCalls++
			b, _ := io.ReadAll(r.Body)
			if !strings.Contains(string(b), "assertion=") {
				w.WriteHeader(400)
				return
			}
			w.Write([]byte(`{"access_token":"at-123","expires_in":3600}`))
		case r.URL.Path == "/v1/projects/pingo-test/messages:send":
			if r.Header.Get("Authorization") != "Bearer at-123" {
				w.WriteHeader(401)
				return
			}
			var m map[string]any
			json.NewDecoder(r.Body).Decode(&m)
			if m["message"].(map[string]any)["token"] == "dead-token-xxxxxxxxxxxx" {
				w.WriteHeader(404)
				w.Write([]byte(`{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}`))
				return
			}
			sent = append(sent, m)
			w.Write([]byte(`{"name":"x"}`))
		default:
			w.WriteHeader(404)
		}
	}))
	defer srv.Close()
	sa, _ := json.Marshal(map[string]string{"project_id": "pingo-test", "client_email": "svc@pingo-test.iam.gserviceaccount.com", "private_key": pemKey, "token_uri": srv.URL + "/token"})
	f, err := NewFCM(string(sa))
	if err != nil {
		t.Fatal(err)
	}
	f.baseURL = srv.URL
	if err := f.Send(context.Background(), "good-token-xxxxxxxxxxxxxx", Message{Kind: "call", Title: "Pingo", Body: "Incoming call"}); err != nil {
		t.Fatal(err)
	}
	f.Send(context.Background(), "good-token-xxxxxxxxxxxxxx", Message{Kind: "message", Title: "Pingo", Body: "New message"})
	if oauthCalls != 1 {
		t.Fatalf("access token not cached: %d", oauthCalls)
	}
	msg := sent[0]["message"].(map[string]any)
	// Calls are data-only (the app shows its own full-screen ringing screen), high priority.
	if msg["notification"] != nil || msg["data"].(map[string]any)["kind"] != "call" || msg["android"].(map[string]any)["priority"] != "HIGH" {
		t.Fatalf("call payload: %v", msg)
	}
	if m2 := sent[1]["message"].(map[string]any); m2["notification"].(map[string]any)["body"] != "New message" {
		t.Fatalf("message payload: %v", m2)
	}
	if len(msg["data"].(map[string]any)) != 1 {
		t.Fatal("push carries more than the kind (no content or identifiers allowed)")
	}
	if err := f.Send(context.Background(), "dead-token-xxxxxxxxxxxx", Message{Kind: "message"}); !errors.Is(err, ErrUnregistered) {
		t.Fatalf("dead token: %v", err)
	}
	if _, err := NewFCM(`{"project_id":"x"}`); err == nil {
		t.Fatal("incomplete credentials accepted")
	}
}

func TestSealRoundTrip(t *testing.T) {
	key := make([]byte, 32)
	for i := range key {
		key[i] = byte(i)
	}
	sealed, err := seal(key, map[string]any{"t": "Lerato Nkosi", "b": "Voice call"})
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(sealed, "Lerato") {
		t.Fatal("name visible in the push")
	}
	raw, _ := base64.StdEncoding.DecodeString(sealed)
	block, _ := aes.NewCipher(key)
	gcm, _ := cipher.NewGCM(block)
	plain, err := gcm.Open(nil, raw[:12], raw[12:], nil)
	if err != nil || !strings.Contains(string(plain), `"t":"Lerato Nkosi"`) {
		t.Fatalf("open: %v %s", err, plain)
	}
	if d := pushData(Message{Kind: "call", sealed: sealed}); d["p"] != sealed || len(d) != 2 {
		t.Fatalf("data: %v", d)
	}
}
