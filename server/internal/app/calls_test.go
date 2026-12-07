package app_test

import (
	"testing"
	"time"
)

func callEvent(typ, id, state string) func(map[string]any) bool {
	return func(e map[string]any) bool {
		if e["type"] != typ {
			return false
		}
		c, _ := e["call"].(map[string]any)
		return c != nil && (id == "" || c["id"] == id) && (state == "" || c["state"] == state)
	}
}

func TestCallsSignallingAndAccess(t *testing.T) {
	a, b, c, outsider := newUser(t, "ca_"), newUser(t, "cb_"), newUser(t, "cc_"), newUser(t, "cx_")
	conv := befriend(t, a, b)
	convC := befriend(t, c, b)
	wsA, wsB := dialWS(t, a.token), dialWS(t, b.token)

	// Outsider can't call into a conversation they're not in.
	if st, _ := outsider.do("POST", "/v1/calls", map[string]any{"conversation_id": conv, "video": true}); st != 404 && st != 403 {
		t.Fatalf("outsider started call: %d", st)
	}
	st, out := a.do("POST", "/v1/calls", map[string]any{"conversation_id": conv, "video": true})
	if st != 201 {
		t.Fatalf("start: %d %v", st, out)
	}
	call := out["call"].(map[string]any)
	id := call["id"].(string)
	if call["state"] != "ringing" || call["video"] != true {
		t.Fatalf("call: %v", call)
	}
	if wsB.waitFor(3*time.Second, callEvent("call.incoming", id, "ringing")) == nil {
		t.Fatal("callee not rung")
	}
	// Access control: outsider can't answer, signal or end; caller can't "accept" own call.
	for _, path := range []string{"/accept", "/end", "/decline"} {
		if st, _ := outsider.do("POST", "/v1/calls/"+id+path, nil); st != 404 {
			t.Fatalf("outsider %s: %d", path, st)
		}
	}
	if st, _ := a.do("POST", "/v1/calls/"+id+"/accept", nil); st != 403 {
		t.Fatalf("caller accepted own call: %d", st)
	}
	// No media negotiation before the callee accepts.
	if st, _ := a.do("POST", "/v1/calls/"+id+"/signal", map[string]any{"kind": "offer", "data": map[string]any{"sdp": "x"}}); st != 409 {
		t.Fatalf("signal before accept: %d", st)
	}
	if st, _ := b.do("POST", "/v1/calls/"+id+"/accept", nil); st != 200 {
		t.Fatal("accept")
	}
	if wsA.waitFor(3*time.Second, callEvent("call.update", id, "active")) == nil {
		t.Fatal("caller not told about answer")
	}
	// A third user calling b gets "busy" immediately.
	if _, o := c.do("POST", "/v1/calls", map[string]any{"conversation_id": convC}); o["call"].(map[string]any)["outcome"] != "busy" {
		t.Fatalf("busy: %v", o)
	}
	// Offer/answer/ICE relay.
	if st, _ := a.do("POST", "/v1/calls/"+id+"/signal", map[string]any{"kind": "offer", "data": map[string]any{"sdp": "v=0 offer"}}); st != 204 {
		t.Fatalf("offer: %d", st)
	}
	if e := wsB.waitFor(3*time.Second, func(e map[string]any) bool { return e["type"] == "call.signal" && e["kind"] == "offer" }); e == nil {
		t.Fatal("offer not relayed")
	}
	if st, _ := b.do("POST", "/v1/calls/"+id+"/signal", map[string]any{"kind": "answer", "data": map[string]any{"sdp": "v=0 answer"}}); st != 204 {
		t.Fatal("answer")
	}
	if wsA.waitFor(3*time.Second, func(e map[string]any) bool { return e["type"] == "call.signal" && e["kind"] == "answer" }) == nil {
		t.Fatal("answer not relayed")
	}
	if st, _ := b.do("POST", "/v1/calls/"+id+"/signal", map[string]any{"kind": "bogus", "data": map[string]any{}}); st != 422 {
		t.Fatal("bogus signal accepted")
	}
	if st, _ := outsider.do("POST", "/v1/calls/"+id+"/signal", map[string]any{"kind": "ice", "data": map[string]any{}}); st != 404 {
		t.Fatal("outsider signalled")
	}
	// End → completed, recorded in the chat history.
	time.Sleep(1100 * time.Millisecond)
	if _, o := a.do("POST", "/v1/calls/"+id+"/end", nil); o["call"].(map[string]any)["outcome"] != "completed" {
		t.Fatalf("end: %v", o)
	}
	if wsB.waitFor(3*time.Second, callEvent("call.update", id, "ended")) == nil {
		t.Fatal("callee not told about hang-up")
	}
	ms := b.messages(t, conv, "after_seq=0")
	last := ms[len(ms)-1]
	if last["content"] == nil && last["payload"] == nil {
		t.Fatalf("no call entry: %v", last)
	}

	// Decline.
	_, o := a.do("POST", "/v1/calls", map[string]any{"conversation_id": conv})
	id2 := o["call"].(map[string]any)["id"].(string)
	if _, o := b.do("POST", "/v1/calls/"+id2+"/decline", nil); o["call"].(map[string]any)["outcome"] != "declined" {
		t.Fatalf("decline: %v", o)
	}
	// Missed after the ring timeout.
	theApp.Calls.RingTimeout = 300 * time.Millisecond
	defer func() { theApp.Calls.RingTimeout = 45 * time.Second }()
	_, o = a.do("POST", "/v1/calls", map[string]any{"conversation_id": conv})
	id3 := o["call"].(map[string]any)["id"].(string)
	if wsA.waitFor(3*time.Second, func(e map[string]any) bool {
		c, _ := e["call"].(map[string]any)
		return e["type"] == "call.update" && c != nil && c["id"] == id3 && c["outcome"] == "missed"
	}) == nil {
		t.Fatal("ring timeout didn't mark missed")
	}
	// History.
	_, h := b.do("GET", "/v1/calls", nil)
	if n := len(h["calls"].([]any)); n < 4 {
		t.Fatalf("history: %d", n)
	}
	if _, h := outsider.do("GET", "/v1/calls", nil); len(h["calls"].([]any)) != 0 {
		t.Fatal("outsider sees calls")
	}
}
