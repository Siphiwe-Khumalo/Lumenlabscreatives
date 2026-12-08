// Package ai is Pip, Pingo's AI assistant. The server is a stateless proxy to the Claude API
// (Anthropic): the app sends the recent conversation with Pip, the server adds the system
// prompt and the API key, enforces a per-account daily limit and returns the reply.
// Conversations with Pip are not stored on the server and are never logged.
package ai

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/anthropics/anthropic-sdk-go/v2"
	"github.com/anthropics/anthropic-sdk-go/v2/option"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"pingo/server/internal/apperr"
)

const (
	Name           = "Pip"
	DefaultModel   = "claude-opus-5-5"
	maxTurns       = 40
	maxMessageLen  = 8000
	maxTotalLen    = 60000
	maxOutputToken = 8000
)

// Turn is one message in the user's conversation with Pip.
type Turn struct {
	Role string `json:"role"` // user | assistant
	Text string `json:"text"`
}

// Reply is Pip's answer.
type Reply struct {
	Text      string `json:"text"`
	Truncated bool   `json:"truncated,omitempty"`
	Refused   bool   `json:"refused,omitempty"`
	UsedToday int    `json:"used_today"`
	Limit     int    `json:"daily_limit"`
}

// Completer calls the model (the Claude API in production, a fake in tests).
type Completer interface {
	Complete(ctx context.Context, system string, turns []Turn) (text string, stop string, err error)
}

type FeatureFlags interface {
	FeatureGuard(ctx context.Context, account uuid.UUID, key string) error
}

type Service struct {
	Flags FeatureFlags
	pool  *pgxpool.Pool
	model Completer
	limit int
	log   *slog.Logger
	now   func() time.Time
}

// NewService: model nil means Pip is switched off (no API key configured).
func NewService(pool *pgxpool.Pool, model Completer, dailyLimit int, log *slog.Logger) *Service {
	if dailyLimit <= 0 {
		dailyLimit = 50
	}
	return &Service{pool: pool, model: model, limit: dailyLimit, log: log, now: time.Now}
}

// Claude is the production Completer, using the official Anthropic Go SDK.
type Claude struct {
	client anthropic.Client
	model  string
}

func NewClaude(apiKey, model string, opts ...option.RequestOption) *Claude {
	if model == "" {
		model = DefaultModel
	}
	opts = append([]option.RequestOption{option.WithAPIKey(apiKey), option.WithMaxRetries(2)}, opts...)
	return &Claude{client: anthropic.NewClient(opts...), model: model}
}

func (c *Claude) Complete(ctx context.Context, system string, turns []Turn) (string, string, error) {
	msgs := make([]anthropic.MessageParam, 0, len(turns))
	for _, t := range turns {
		if t.Role == "assistant" {
			msgs = append(msgs, anthropic.NewAssistantMessage(anthropic.NewTextBlock(t.Text)))
		} else {
			msgs = append(msgs, anthropic.NewUserMessage(anthropic.NewTextBlock(t.Text)))
		}
	}
	resp, err := c.client.Messages.New(ctx, anthropic.MessageNewParams{
		Model:        anthropic.Model(c.model),
		MaxTokens:    maxOutputToken,
		System:       []anthropic.TextBlockParam{{Text: system}},
		Messages:     msgs,
		OutputConfig: anthropic.OutputConfigParam{Effort: anthropic.OutputConfigEffortLow}, // chat: quick, cheaper answers
	})
	if err != nil {
		return "", "", err
	}
	var b strings.Builder
	for _, block := range resp.Content {
		if t, ok := block.AsAny().(anthropic.TextBlock); ok {
			b.WriteString(t.Text)
		}
	}
	return b.String(), string(resp.StopReason), nil
}

func (s *Service) systemPrompt() string {
	return `You are Pip, the AI assistant inside Pingo, a messaging app. People open a chat with you to ask questions, get help writing or replying to messages, brainstorm, translate, summarise or learn something.

Today's date is ` + s.now().UTC().Format("2 January 2006") + `.

How to answer:
- You're read on a phone screen. Keep answers short and conversational unless the person asks for detail. No tables or headings; short paragraphs and simple "•" bullets are fine.
- When asked to write or rewrite a message, give just the message text, ready to copy.
- Match the person's language.
- You can't see the person's chats, contacts or files, and you can't send messages, make calls or take actions in Pingo. Say so plainly if asked.
- You don't know who the person is. Never ask for passwords, codes or other sensitive personal details.
- If you're unsure or something may be out of date, say so.`
}

// Status says whether Pip can be used and how much of today's limit is left.
func (s *Service) Status(ctx context.Context, account uuid.UUID) (map[string]any, error) {
	avail, reason := s.model != nil, ""
	if !avail {
		reason = "Pip isn't set up on this server yet."
	} else if s.Flags != nil && s.Flags.FeatureGuard(ctx, account, "pingo_ai") != nil {
		avail, reason = false, "Pip is switched off right now."
	}
	used := 0
	err := s.pool.QueryRow(ctx, `SELECT requests FROM ai_usage WHERE account_id = $1 AND day = $2`, account, s.day()).Scan(&used)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	return map[string]any{"name": Name, "available": avail, "reason": reason, "used_today": used, "daily_limit": s.limit}, nil
}

func (s *Service) day() string { return s.now().UTC().Format("2006-01-02") }

func clean(turns []Turn) ([]Turn, error) {
	if len(turns) > maxTurns {
		turns = turns[len(turns)-maxTurns:]
	}
	var out []Turn
	total := 0
	for _, t := range turns {
		t.Text = strings.TrimSpace(t.Text)
		if t.Role != "user" && t.Role != "assistant" {
			return nil, apperr.Invalid("invalid_role", "Unknown message role")
		}
		if t.Text == "" || !utf8.ValidString(t.Text) {
			continue
		}
		if len(t.Text) > maxMessageLen {
			return nil, apperr.Invalid("too_long", fmt.Sprintf("Messages to %s can be up to %d characters", Name, maxMessageLen))
		}
		if len(out) == 0 && t.Role != "user" {
			continue // the conversation must start with the person
		}
		if len(out) > 0 && out[len(out)-1].Role == t.Role {
			out[len(out)-1].Text += "\n\n" + t.Text
		} else {
			out = append(out, t)
		}
		total += len(t.Text)
	}
	for total > maxTotalLen && len(out) > 2 { // keep the newest context
		total -= len(out[0].Text) + len(out[1].Text)
		out = out[2:]
	}
	if len(out) == 0 || out[len(out)-1].Role != "user" {
		return nil, apperr.Invalid("empty_message", "Type a message for "+Name)
	}
	return out, nil
}

// Chat sends the conversation to the model and returns Pip's reply.
func (s *Service) Chat(ctx context.Context, account uuid.UUID, turns []Turn) (Reply, error) {
	if s.model == nil {
		return Reply{}, &apperr.Error{Status: 503, Code: "ai_unavailable", Detail: Name + " isn't set up on this server yet"}
	}
	if s.Flags != nil {
		if err := s.Flags.FeatureGuard(ctx, account, "pingo_ai"); err != nil {
			return Reply{}, err
		}
	}
	turns, err := clean(turns)
	if err != nil {
		return Reply{}, err
	}
	day := s.day()
	var used int
	err = s.pool.QueryRow(ctx, `INSERT INTO ai_usage (account_id, day, requests) VALUES ($1, $2, 1)
		ON CONFLICT (account_id, day) DO UPDATE SET requests = ai_usage.requests + 1 WHERE ai_usage.requests < $3
		RETURNING requests`, account, day, s.limit).Scan(&used)
	if errors.Is(err, pgx.ErrNoRows) {
		return Reply{}, &apperr.Error{Status: 429, Code: "ai_daily_limit", Detail: fmt.Sprintf("You've used all %d messages with %s today. Try again tomorrow.", s.limit, Name)}
	}
	if err != nil {
		return Reply{}, err
	}
	refund := func() {
		_, _ = s.pool.Exec(context.WithoutCancel(ctx), `UPDATE ai_usage SET requests = requests - 1 WHERE account_id = $1 AND day = $2 AND requests > 0`, account, day)
	}
	cctx, cancel := context.WithTimeout(ctx, 90*time.Second)
	defer cancel()
	text, stop, err := s.model.Complete(cctx, s.systemPrompt(), turns)
	if err != nil {
		refund()
		var ae *anthropic.Error
		status := 0
		if errors.As(err, &ae) {
			status = ae.StatusCode
		}
		s.log.Warn("ai request failed", "status", status, "timeout", errors.Is(err, context.DeadlineExceeded)) // never the content
		switch {
		case status == 429 || status == 529:
			return Reply{}, &apperr.Error{Status: 503, Code: "ai_busy", Detail: Name + " is very busy right now. Try again in a minute."}
		case status == 401 || status == 403:
			return Reply{}, &apperr.Error{Status: 503, Code: "ai_unavailable", Detail: Name + " isn't set up correctly on this server"}
		default:
			return Reply{}, &apperr.Error{Status: 502, Code: "ai_failed", Detail: Name + " couldn't answer just now. Try again."}
		}
	}
	r := Reply{Text: strings.TrimSpace(text), UsedToday: used, Limit: s.limit}
	switch anthropic.StopReason(stop) {
	case anthropic.StopReasonRefusal:
		r.Refused = true
		if r.Text == "" {
			r.Text = "Sorry, I can't help with that one."
		}
	case anthropic.StopReasonMaxTokens:
		r.Truncated = true
	}
	if r.Text == "" {
		refund()
		return Reply{}, &apperr.Error{Status: 502, Code: "ai_failed", Detail: Name + " couldn't answer just now. Try again."}
	}
	return r, nil
}
