// Package mail sends transactional email through a provider-independent interface.
// Adapters: Resend (HTTPS API) and Memory (tests and local development: nothing leaves the
// process). The API key lives only in server environment variables and is never logged.
package mail

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"sync"
	"time"
)

// Message is a plain-text email.
type Message struct {
	To, Subject, Text string
}

// Sender delivers email.
type Sender interface {
	Send(ctx context.Context, m Message) error
	Name() string
}

// Resend delivers through https://resend.com (free tier: 3,000 emails/month; without a verified
// domain it can only send from onboarding@resend.dev to the Resend account owner's address).
type Resend struct {
	APIKey, From string
	HTTP         *http.Client
	Endpoint     string // default https://api.resend.com/emails
}

func (r *Resend) Name() string { return "resend" }

func (r *Resend) Send(ctx context.Context, m Message) error {
	body, _ := json.Marshal(map[string]any{"from": r.From, "to": []string{m.To}, "subject": m.Subject, "text": m.Text})
	ep := r.Endpoint
	if ep == "" {
		ep = "https://api.resend.com/emails"
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, ep, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+r.APIKey)
	req.Header.Set("Content-Type", "application/json")
	c := r.HTTP
	if c == nil {
		c = &http.Client{Timeout: 15 * time.Second}
	}
	res, err := c.Do(req)
	if err != nil {
		return fmt.Errorf("resend: %w", err)
	}
	defer res.Body.Close()
	if res.StatusCode >= 300 {
		msg, _ := io.ReadAll(io.LimitReader(res.Body, 300))
		return fmt.Errorf("resend: status %d: %s", res.StatusCode, strings.TrimSpace(string(msg)))
	}
	return nil
}

// Memory keeps messages in memory. Used by automated tests and local development (the dev-only
// /v1/dev/mail endpoint reads it so you can register without a mail provider).
type Memory struct {
	mu   sync.Mutex
	msgs []Message
}

func (m *Memory) Name() string { return "memory" }

func (m *Memory) Send(_ context.Context, msg Message) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.msgs = append(m.msgs, msg)
	if len(m.msgs) > 500 {
		m.msgs = m.msgs[len(m.msgs)-500:]
	}
	return nil
}

// Latest returns the newest message to an address.
func (m *Memory) Latest(to string) (Message, bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	to = strings.ToLower(strings.TrimSpace(to))
	for i := len(m.msgs) - 1; i >= 0; i-- {
		if strings.ToLower(m.msgs[i].To) == to {
			return m.msgs[i], true
		}
	}
	return Message{}, false
}

// Count returns how many messages were sent to an address.
func (m *Memory) Count(to string) int {
	m.mu.Lock()
	defer m.mu.Unlock()
	n := 0
	for _, x := range m.msgs {
		if strings.EqualFold(x.To, to) {
			n++
		}
	}
	return n
}

// New builds the configured sender: "memory" or "resend".
func New(provider, apiKey, from string) (Sender, error) {
	switch provider {
	case "", "memory":
		return &Memory{}, nil
	case "none":
		return nil, nil // no email delivery (temporary deferred-verification mode)
	case "resend":
		if apiKey == "" || from == "" {
			return nil, errors.New("mail: PINGO_RESEND_API_KEY and PINGO_MAIL_FROM are required for the resend provider")
		}
		return &Resend{APIKey: apiKey, From: from}, nil
	}
	return nil, fmt.Errorf("mail: unknown provider %q", provider)
}
