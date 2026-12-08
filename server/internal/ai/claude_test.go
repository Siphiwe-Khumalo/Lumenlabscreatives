package ai

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/anthropics/anthropic-sdk-go/v2/option"
)

// The request the SDK sends to the Messages API (against a local fake, never the real API).
func TestClaudeRequestShape(t *testing.T) {
	var got map[string]any
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/v1/messages" || r.Header.Get("Authorization") != "Bearer test-key" {
			t.Errorf("path %s, no credentials; headers %v", r.URL.Path, len(r.Header))
		}
		b, _ := io.ReadAll(r.Body)
		_ = json.Unmarshal(b, &got)
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{"id":"msg_1","type":"message","role":"assistant","model":"claude-opus-5-5",
			"content":[{"type":"thinking","thinking":"","signature":"s"},{"type":"text","text":"Hi there"}],
			"stop_reason":"end_turn","usage":{"input_tokens":5,"output_tokens":3}}`))
	}))
	defer srv.Close()
	c := NewClaude("test-key", "", option.WithBaseURL(srv.URL))
	text, stop, err := c.Complete(context.Background(), "sys", []Turn{{"user", "a"}, {"assistant", "b"}, {"user", "c"}})
	if err != nil || text != "Hi there" || stop != "end_turn" {
		t.Fatalf("%q %q %v", text, stop, err)
	}
	if got["model"] != DefaultModel || got["output_config"].(map[string]any)["effort"] != "low" || len(got["messages"].([]any)) != 3 {
		t.Fatalf("request: %v", got)
	}
	if sys := got["system"].([]any)[0].(map[string]any); sys["text"] != "sys" {
		t.Fatalf("system: %v", sys)
	}
}
