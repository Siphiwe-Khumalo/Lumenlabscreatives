package app_test

import (
	"bytes"
	"context"
	"io"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"pingo/server/internal/ai"
)

// ---- Pip (fake model; the real Claude API is never called in tests) ----

type fakeAI struct {
	mu     sync.Mutex
	system string
	turns  []ai.Turn
	stop   string
}

var theAI = &fakeAI{}

func (f *fakeAI) Complete(_ context.Context, system string, turns []ai.Turn) (string, string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.system, f.turns = system, turns
	if f.stop == "refusal" {
		return "", "refusal", nil
	}
	return "Echo: " + turns[len(turns)-1].Text, "end_turn", nil
}

func TestPipAssistant(t *testing.T) {
	u := newUser(t, "pip_")
	st, s := u.do("GET", "/v1/ai/status", nil)
	if st != 200 || s["available"] != true || s["name"] != "Pip" || jsonNum(s["daily_limit"]) != "3" {
		t.Fatalf("status: %d %v", st, s)
	}
	secret := "my private question zebra-42"
	st, r := u.do("POST", "/v1/ai/chat", map[string]any{"messages": []map[string]any{
		{"role": "assistant", "text": "dropped: must start with the user"},
		{"role": "user", "text": "hi"}, {"role": "assistant", "text": "Hello!"}, {"role": "user", "text": secret},
	}})
	if st != 200 || r["text"] != "Echo: "+secret || jsonNum(r["used_today"]) != "1" {
		t.Fatalf("chat: %d %v", st, r)
	}
	theAI.mu.Lock()
	if len(theAI.turns) != 3 || theAI.turns[0].Role != "user" || !strings.Contains(theAI.system, "Pip") || strings.Contains(theAI.system, u.name) {
		t.Fatalf("model got %v / identity leaked", theAI.turns)
	}
	theAI.stop = "refusal"
	theAI.mu.Unlock()
	if _, r := u.do("POST", "/v1/ai/chat", map[string]any{"messages": []map[string]any{{"role": "user", "text": "x"}}}); r["refused"] != true || r["text"] == "" {
		t.Fatalf("refusal: %v", r)
	}
	theAI.mu.Lock()
	theAI.stop = ""
	theAI.mu.Unlock()
	if st, _ := u.do("POST", "/v1/ai/chat", map[string]any{"messages": []map[string]any{{"role": "user", "text": "   "}}}); st != 422 {
		t.Fatalf("empty: %d", st)
	}
	u.do("POST", "/v1/ai/chat", map[string]any{"messages": []map[string]any{{"role": "user", "text": "3"}}})
	if st, r := u.do("POST", "/v1/ai/chat", map[string]any{"messages": []map[string]any{{"role": "user", "text": "4"}}}); st != 429 {
		t.Fatalf("daily limit not enforced: %d %v", st, r)
	}
	if strings.Contains(logBuf.String(), secret) {
		t.Fatal("Pip conversation leaked into logs")
	}
}

// ---- group invite links ----

func TestGroupInviteLinks(t *testing.T) {
	owner, member, joiner, other := newUser(t, "gi_o"), newUser(t, "gi_m"), newUser(t, "gi_j"), newUser(t, "gi_x")
	g := newGroup(t, owner, "Invite crew", member)
	if st, _ := member.do("POST", "/v1/conversations/"+g+"/invite", nil); st != 403 {
		t.Fatalf("non-admin made link: %d", st)
	}
	if st, _ := other.do("POST", "/v1/conversations/"+g+"/invite", nil); st != 404 {
		t.Fatalf("outsider made link: %d", st)
	}
	_, o := owner.do("POST", "/v1/conversations/"+g+"/invite", nil)
	code, _ := o["code"].(string)
	if len(code) < 20 {
		t.Fatalf("code: %v", o)
	}
	if _, o2 := owner.do("POST", "/v1/conversations/"+g+"/invite", nil); o2["code"] != code {
		t.Fatal("link changed without reset")
	}
	st, pv := joiner.do("GET", "/v1/invites/"+code, nil)
	if st != 200 || pv["title"] != "Invite crew" || jsonNum(pv["member_count"]) != "2" || pv["already_member"] != false {
		t.Fatalf("preview: %d %v", st, pv)
	}
	st, c := joiner.do("POST", "/v1/invites/"+code+"/join", nil)
	if st != 200 || c["id"] != g {
		t.Fatalf("join: %d %v", st, c)
	}
	if m := memberIDs(c)[joiner.id]; m == nil || m["state"] != "active" {
		t.Fatalf("joiner not active: %v", m)
	}
	if st, _ := joiner.send(g, "hello all", nil); st != 201 {
		t.Fatalf("joiner can't post: %d", st)
	}
	// Reset kills the old link.
	_, o3 := owner.do("POST", "/v1/conversations/"+g+"/invite?reset=1", nil)
	if o3["code"] == code {
		t.Fatal("reset kept code")
	}
	if st, _ := other.do("POST", "/v1/invites/"+code+"/join", nil); st != 404 {
		t.Fatalf("old link still works: %d", st)
	}
	if st, _ := owner.do("DELETE", "/v1/conversations/"+g+"/invite", nil); st != 204 {
		t.Fatalf("revoke: %d", st)
	}
	if st, _ := other.do("GET", "/v1/invites/"+o3["code"].(string), nil); st != 404 {
		t.Fatal("revoked link works")
	}
	// The public page never shows the group name.
	resp, body := getPage(t, "/g/"+code)
	if resp != 200 || strings.Contains(body, "Invite crew") || !strings.Contains(body, "invited") {
		t.Fatalf("page: %d", resp)
	}
}

// ---- group calls (mesh) ----

func TestGroupCalls(t *testing.T) {
	a, b, c, d := newUser(t, "gc_a"), newUser(t, "gc_b"), newUser(t, "gc_c"), newUser(t, "gc_d")
	g := newGroup(t, a, "Call crew", b, c, d)
	wsA, wsB, wsC := dialWS(t, a.token), dialWS(t, b.token), dialWS(t, c.token)
	st, out := a.do("POST", "/v1/calls", map[string]any{"conversation_id": g})
	if st != 201 {
		t.Fatalf("start: %d %v", st, out)
	}
	call := out["call"].(map[string]any)
	id := call["id"].(string)
	if call["group"] != true || len(call["participants"].([]any)) != 3 {
		t.Fatalf("group call: %v", call)
	}
	for _, ws := range []*wsConn{wsB, wsC} {
		if ws.waitFor(3*time.Second, callEvent("call.incoming", id, "ringing")) == nil {
			t.Fatal("member not rung")
		}
	}
	// d declines; the call keeps ringing for the others.
	if _, o := d.do("POST", "/v1/calls/"+id+"/decline", nil); o["call"].(map[string]any)["state"] != "ringing" {
		t.Fatalf("one decline ended the group call: %v", o)
	}
	if st, _ := b.do("POST", "/v1/calls/"+id+"/accept", nil); st != 200 {
		t.Fatal("b accept")
	}
	if wsA.waitFor(3*time.Second, callEvent("call.update", id, "active")) == nil {
		t.Fatal("not active")
	}
	// Pressing call in the group again joins the live call instead of starting another.
	_, o := c.do("POST", "/v1/calls", map[string]any{"conversation_id": g})
	if o["call"].(map[string]any)["id"] != id {
		t.Fatalf("second start made a new call: %v", o)
	}
	if st, _ := c.do("POST", "/v1/calls/"+id+"/accept", nil); st != 200 {
		t.Fatal("c join")
	}
	// Addressed signals reach only their recipient.
	if st, _ := b.do("POST", "/v1/calls/"+id+"/signal", map[string]any{"kind": "offer", "to": c.id, "data": map[string]any{"sdp": "b->c"}}); st != 204 {
		t.Fatalf("signal: %d", st)
	}
	if e := wsC.waitFor(3*time.Second, func(e map[string]any) bool { return e["type"] == "call.signal" && e["from"] == b.id }); e == nil {
		t.Fatal("c didn't get b's offer")
	}
	if wsA.waitFor(500*time.Millisecond, func(e map[string]any) bool { return e["type"] == "call.signal" && e["from"] == b.id }) != nil {
		t.Fatal("a got a signal meant for c")
	}
	if st, _ := b.do("POST", "/v1/calls/"+id+"/signal", map[string]any{"kind": "offer", "data": map[string]any{}}); st != 422 {
		t.Fatalf("unaddressed offer: %d", st)
	}
	if st, _ := d.do("POST", "/v1/calls/"+id+"/signal", map[string]any{"kind": "ice", "to": a.id, "data": map[string]any{}}); st != 403 {
		t.Fatalf("non-joined signalled: %d", st)
	}
	// The caller leaves: the call goes on for b and c.
	if _, o := a.do("POST", "/v1/calls/"+id+"/end", nil); o["call"].(map[string]any)["state"] != "active" || o["call"].(map[string]any)["caller_left"] != true {
		t.Fatalf("caller leaving ended the call: %v", o)
	}
	// a can start/join again (they're not "busy").
	if _, o := a.do("POST", "/v1/calls", map[string]any{"conversation_id": g}); o["call"].(map[string]any)["id"] != id {
		t.Fatal("a can't find live call")
	}
	b.do("POST", "/v1/calls/"+id+"/end", nil)
	// Only c left → the call ends.
	if wsC.waitFor(3*time.Second, callEvent("call.update", id, "ended")) == nil {
		t.Fatal("call didn't end when one person remained")
	}
}

func getPage(t *testing.T, path string) (int, string) {
	t.Helper()
	resp, err := server.Client().Get(server.URL + path)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	b, _ := io.ReadAll(resp.Body)
	return resp.StatusCode, string(b)
}

func TestNicknamesArePrivate(t *testing.T) {
	a, b, c := newUser(t, "nk_a"), newUser(t, "nk_b"), newUser(t, "nk_c")
	if st, _ := a.do("PUT", "/v1/nicknames/"+b.id, map[string]any{"nickname": "  My   Love ❤️ "}); st != 204 {
		t.Fatalf("set: %d", st)
	}
	_, m := a.do("GET", "/v1/nicknames", nil)
	if m["nicknames"].(map[string]any)[b.id] != "My Love ❤️" {
		t.Fatalf("get: %v", m)
	}
	for _, u := range []user{b, c} { // nobody else sees it, not even the person nicknamed
		if _, m := u.do("GET", "/v1/nicknames", nil); len(m["nicknames"].(map[string]any)) != 0 {
			t.Fatalf("leaked to %s: %v", u.name, m)
		}
	}
	if st, _ := a.do("PUT", "/v1/nicknames/"+a.id, map[string]any{"nickname": "me"}); st != 422 {
		t.Fatalf("self nickname: %d", st)
	}
	if st, _ := a.do("PUT", "/v1/nicknames/"+b.id, map[string]any{"nickname": strings.Repeat("x", 41)}); st != 422 {
		t.Fatalf("too long: %d", st)
	}
	a.do("DELETE", "/v1/nicknames/"+b.id, nil)
	if _, m := a.do("GET", "/v1/nicknames", nil); len(m["nicknames"].(map[string]any)) != 0 {
		t.Fatalf("not cleared: %v", m)
	}
}

func TestBlockReportAndMessageYourself(t *testing.T) {
	a, b, c := newUser(t, "bl_a"), newUser(t, "bl_b"), newUser(t, "bl_c")
	conv := befriend(t, a, b)
	// a blocks b: b can't message or call a; a can't either until unblocking.
	if st, _ := a.do("PUT", "/v1/blocks/"+b.id, nil); st != 204 {
		t.Fatalf("block: %d", st)
	}
	if st, _ := b.send(conv, "hello?", nil); st != 403 {
		t.Fatalf("blocked user sent: %d", st)
	}
	if st, _ := a.send(conv, "hi", nil); st != 403 {
		t.Fatalf("blocker sent while blocking: %d", st)
	}
	if st, _ := b.do("POST", "/v1/calls", map[string]any{"conversation_id": conv}); st != 403 {
		t.Fatalf("blocked user called: %d", st)
	}
	if st, _ := b.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": a.name}); st != 404 {
		t.Fatalf("blocked user opened chat: %d", st)
	}
	if _, l := a.do("GET", "/v1/blocks", nil); len(l["blocked"].([]any)) != 1 {
		t.Fatalf("list: %v", l)
	}
	// Unblock: messaging works again.
	a.do("DELETE", "/v1/blocks/"+b.id, nil)
	if st, _ := b.send(conv, "back", nil); st != 201 {
		t.Fatalf("after unblock: %d", st)
	}
	// Report (+ block in one go); bad reason rejected; can't report yourself.
	if st, _ := c.do("POST", "/v1/reports", map[string]any{"account_id": a.id, "reason": "spam", "details": "sends links", "block": true}); st != 204 {
		t.Fatalf("report: %d", st)
	}
	if st, _ := c.do("POST", "/v1/reports", map[string]any{"account_id": a.id, "reason": "nope"}); st != 422 {
		t.Fatalf("bad reason: %d", st)
	}
	if st, _ := c.do("POST", "/v1/reports", map[string]any{"account_id": c.id, "reason": "spam"}); st != 422 {
		t.Fatalf("self report: %d", st)
	}
	if _, l := c.do("GET", "/v1/blocks", nil); len(l["blocked"].([]any)) != 1 {
		t.Fatalf("report+block didn't block: %v", l)
	}
	// Message yourself: opening a chat with your own username gives a one-person chat.
	st, self := a.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": a.name})
	if st != 200 && st != 201 {
		t.Fatalf("self chat: %d %v", st, self)
	}
	if n := len(self["members"].([]any)); n != 1 {
		t.Fatalf("self chat members: %d", n)
	}
	if st, _ := a.send(self["id"].(string), "note to self", nil); st != 201 {
		t.Fatalf("send to self: %d", st)
	}
	_, again := a.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": a.name})
	if again["id"] != self["id"] {
		t.Fatal("second self chat created")
	}
}

func TestStatusReactionsAndComments(t *testing.T) {
	a, b, outsider := newUser(t, "sc_a"), newUser(t, "sc_b"), newUser(t, "sc_x")
	befriend(t, a, b)
	st, out := postStatus(t, a, map[string]any{"kind": "text", "body": "Braai tonight 🔥", "audience": "contacts"})
	if st != 201 {
		t.Fatalf("post: %d %v", st, out)
	}
	id := out["id"].(string)
	if st, _ := b.do("POST", "/v1/status/"+id+"/view", map[string]any{"reaction": "❤️"}); st != 204 {
		t.Fatalf("react: %d", st)
	}
	st, cm := b.do("POST", "/v1/status/"+id+"/comments", map[string]any{"body": "I'm coming!"})
	if st != 201 {
		t.Fatalf("comment: %d %v", st, cm)
	}
	if st, _ := outsider.do("POST", "/v1/status/"+id+"/comments", map[string]any{"body": "hi"}); st != 404 {
		t.Fatalf("outsider commented: %d", st)
	}
	if st, _ := outsider.do("GET", "/v1/status/"+id+"/social", nil); st != 404 {
		t.Fatalf("outsider saw social: %d", st)
	}
	_, soc := a.do("GET", "/v1/status/"+id+"/social", nil)
	if jsonNum(soc["reactions"].(map[string]any)["❤️"]) != "1" || len(soc["comments"].([]any)) != 1 {
		t.Fatalf("social: %v", soc)
	}
	c0 := soc["comments"].([]any)[0].(map[string]any)
	if c0["body"] != "I'm coming!" || c0["can_delete"] != true || c0["name"] == "" {
		t.Fatalf("comment: %v", c0)
	}
	_, bs := b.do("GET", "/v1/status/"+id+"/social", nil)
	if bs["mine"] != "❤️" {
		t.Fatalf("mine: %v", bs["mine"])
	}
	// The status author can remove any comment.
	if st, _ := a.do("DELETE", "/v1/status/"+id+"/comments/"+cm["id"].(string), nil); st != 204 {
		t.Fatalf("author delete: %d", st)
	}
	if st, _ := b.do("POST", "/v1/status/"+id+"/comments", map[string]any{"body": strings.Repeat("x", 501)}); st != 422 {
		t.Fatalf("long comment: %d", st)
	}
}

func TestChannelComments(t *testing.T) {
	owner, member, outsider := newUser(t, "cc_o"), newUser(t, "cc_m"), newUser(t, "cc_x")
	st, c := owner.do("POST", "/v1/communities", map[string]any{"handle": uniq("news"), "name": "Res News", "visibility": "public"})
	if st != 201 {
		t.Fatalf("create: %d %v", st, c)
	}
	ann := channel(c, "announcements")
	if st, _ := member.do("POST", "/v1/communities/"+c["id"].(string)+"/join", nil); st != 200 {
		t.Fatalf("join: %d", st)
	}
	_, post := owner.send(ann, "Water off on Friday 💧", nil)
	seq := jsonNum(post["seq"])
	base := "/v1/conversations/" + ann + "/messages/" + seq + "/comments"
	// Members can comment on announcements even though only admins post.
	st, cm := member.do("POST", base, map[string]any{"body": "Thanks for the heads up"})
	if st != 201 {
		t.Fatalf("comment: %d %v", st, cm)
	}
	if st, _ := outsider.do("POST", base, map[string]any{"body": "hi"}); st != 404 {
		t.Fatalf("outsider commented: %d", st)
	}
	_, list := owner.do("GET", base, nil)
	cs := list["comments"].([]any)
	if len(cs) != 1 || cs[0].(map[string]any)["can_delete"] != true || cs[0].(map[string]any)["name"] == "" {
		t.Fatalf("list: %v", list)
	}
	_, counts := member.do("GET", "/v1/conversations/"+ann+"/comment-counts", nil)
	if jsonNum(counts["counts"].(map[string]any)[seq]) != "1" {
		t.Fatalf("counts: %v", counts)
	}
	if st, _ := member.do("POST", "/v1/conversations/"+ann+"/messages/999999/comments", map[string]any{"body": "x"}); st != 404 {
		t.Fatalf("comment on missing post: %d", st)
	}
	// The owner (channel admin) can remove any comment.
	if st, _ := owner.do("DELETE", base+"/"+cm["id"].(string), nil); st != 204 {
		t.Fatalf("admin delete: %d", st)
	}
}

func TestCommunityBoard(t *testing.T) {
	owner, member, outsider := newUser(t, "bd_o"), newUser(t, "bd_m"), newUser(t, "bd_x")
	_, c := owner.do("POST", "/v1/communities", map[string]any{"handle": uniq("res"), "name": "Res 4", "visibility": "public"})
	id := c["id"].(string)
	board := channel(c, "whats-happening")
	if board == "" {
		t.Fatalf("no board: %v", c["channels"])
	}
	member.do("POST", "/v1/communities/"+id+"/join", nil)
	// Any member posts on the board; outsiders can't.
	if st, _ := member.send(board, "Selling a bar fridge, R800 🧊", nil); st != 201 {
		t.Fatalf("member post: %d", st)
	}
	if st, _ := outsider.send(board, "spam", nil); st != 404 {
		t.Fatalf("outsider post: %d", st)
	}
	// Ensure is idempotent: still exactly one board.
	_, again := member.do("POST", "/v1/communities/"+id+"/board", nil)
	n := 0
	for _, ch := range again["channels"].([]any) {
		if ch.(map[string]any)["kind"] == "board" {
			n++
		}
	}
	if n != 1 {
		t.Fatalf("boards: %d", n)
	}
	if st, _ := outsider.do("POST", "/v1/communities/"+id+"/board", nil); st != 404 {
		t.Fatalf("outsider ensure: %d", st)
	}
}

func TestOfficialAnnouncements(t *testing.T) {
	u := newUser(t, "an_")
	_, l := u.do("GET", "/v1/announcements", nil)
	found := false
	for _, a := range l["announcements"].([]any) {
		found = found || strings.HasPrefix(a.(map[string]any)["title"].(string), "Welcome to Pingo")
	}
	if !found {
		t.Fatalf("welcome missing: %v", l)
	}
	// Only the admin password can post.
	if st, _ := adminDo(t, "wrong-token-wrong-token-wrong-token-1234", "POST", "/v1/admin/announcements", map[string]any{"title": "x"}); st != 404 {
		t.Fatalf("bad token posted: %d", st)
	}
	if st, _ := u.do("POST", "/v1/admin/announcements", map[string]any{"title": "x"}); st != 404 {
		t.Fatalf("user posted: %d", st)
	}
	st, a := adminDo(t, testAdminToken, "POST", "/v1/admin/announcements", map[string]any{
		"title": "New: boards 🎉", "body": "Try it", "button_label": "Open", "button_action": "open:communities"})
	if st != 201 {
		t.Fatalf("post: %d %v", st, a)
	}
	for _, bad := range []map[string]any{
		{"title": ""},
		{"title": "x", "image_url": "http://insecure"},
		{"title": "x", "button_label": "Go", "button_action": "javascript:alert(1)"},
		{"title": "x", "button_label": "Go"},
	} {
		if st, _ := adminDo(t, testAdminToken, "POST", "/v1/admin/announcements", bad); st != 422 {
			t.Fatalf("accepted %v: %d", bad, st)
		}
	}
	_, l = u.do("GET", "/v1/announcements", nil)
	if l["announcements"].([]any)[0].(map[string]any)["title"] != "New: boards 🎉" {
		t.Fatal("newest not first")
	}
	if st, _ := adminDo(t, testAdminToken, "DELETE", "/v1/admin/announcements/"+a["id"].(string), nil); st != 204 {
		t.Fatalf("delete: %d", st)
	}
	if st, body := getPage(t, "/admin/announce"); st != 200 || strings.Contains(body, testAdminToken) || !strings.Contains(body, "Send to everyone") {
		t.Fatalf("admin page: %d", st)
	}
}

func TestOfficialPushImagesAndMute(t *testing.T) {
	fp := &fakePush{}
	theApp.Push.SetSender(fp)
	defer theApp.Push.SetSender(nil)
	a, b := newUser(t, "op_a"), newUser(t, "op_b")
	a.do("PUT", "/v1/devices/push-token", map[string]any{"platform": "android", "token": "op-a-token-0123456789"})
	b.do("PUT", "/v1/devices/push-token", map[string]any{"platform": "android", "token": "op-b-token-0123456789"})
	if st, _ := b.do("PUT", "/v1/announcements/mute", nil); st != 204 {
		t.Fatalf("mute: %d", st)
	}
	if _, m := b.do("GET", "/v1/announcements/mute", nil); m["muted"] != true {
		t.Fatalf("mute state: %v", m)
	}
	// Upload a picture as admin and use it.
	req, _ := http.NewRequest("POST", server.URL+"/v1/admin/announcements/images", bytes.NewReader(testPNG(8, 8)))
	req.Header.Set("Authorization", "Bearer "+testAdminToken)
	res, err := http.DefaultClient.Do(req)
	if err != nil || res.StatusCode != 201 {
		t.Fatalf("upload: %v %v", err, res.StatusCode)
	}
	img := decodeJSON(res)["image_url"].(string)
	res.Body.Close()
	if st, _ := getPage(t, img); st != 200 {
		t.Fatalf("image fetch: %d", st)
	}
	st, an := adminDo(t, testAdminToken, "POST", "/v1/admin/announcements", map[string]any{"title": "Big news 📣", "image_url": img})
	if st != 201 {
		t.Fatalf("post: %d %v", st, an)
	}
	defer adminDo(t, testAdminToken, "DELETE", "/v1/admin/announcements/"+an["id"].(string), nil)
	var got []string
	for i := 0; i < 150; i++ {
		got = fp.list()
		if len(got) > 0 {
			time.Sleep(100 * time.Millisecond)
			got = fp.list()
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	sawA, sawB := false, false
	for _, x := range got {
		sawA = sawA || strings.HasPrefix(x, "op-a-token-0123456789|announcement|Big news")
		sawB = sawB || strings.HasPrefix(x, "op-b-token")
	}
	if !sawA || sawB {
		t.Fatalf("broadcast a=%v b(muted)=%v: %v", sawA, sawB, got)
	}
	// Silent post: no notification.
	fp.mu.Lock()
	fp.sent = nil
	fp.mu.Unlock()
	_, quiet := adminDo(t, testAdminToken, "POST", "/v1/admin/announcements", map[string]any{"title": "quiet", "notify": false})
	defer adminDo(t, testAdminToken, "DELETE", "/v1/admin/announcements/"+quiet["id"].(string), nil)
	time.Sleep(300 * time.Millisecond)
	for _, x := range fp.list() {
		if strings.Contains(x, "quiet") {
			t.Fatal("silent post notified")
		}
	}
}
