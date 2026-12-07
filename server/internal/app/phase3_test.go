package app_test

// Phase 3 integration tests: groups, replies, reactions, edit/delete, typing, read receipts,
// attachments and search — against real PostgreSQL, HTTP and WebSocket.

import (
	"bytes"
	"context"
	"encoding/json"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"io"
	"net/http"
	"net/url"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/google/uuid"
)

// --- helpers ---

type user struct {
	*client
	name string
	id   string
}

func newUser(t *testing.T, prefix string) user {
	c, out := register(t, uniq(prefix))
	_, me := c.do("GET", "/v1/me", nil)
	return user{client: c, name: me["username"].(string), id: out["account_id"].(string)}
}

func (u user) send(convID, text string, extra map[string]any) (int, map[string]any) {
	body := map[string]any{"client_msg_id": uuid.Must(uuid.NewV7()).String(), "envelope": "plain-v0", "payload": payload(text)}
	for k, v := range extra {
		body[k] = v
	}
	return u.do("POST", "/v1/conversations/"+convID+"/messages", body)
}

func (u user) sendContent(convID string, content map[string]any, extra map[string]any) (int, map[string]any) {
	p, _ := json.Marshal(content)
	body := map[string]any{"client_msg_id": uuid.Must(uuid.NewV7()).String(), "envelope": "plain-v0", "payload": p}
	for k, v := range extra {
		body[k] = v
	}
	return u.do("POST", "/v1/conversations/"+convID+"/messages", body)
}

func (u user) messages(t *testing.T, convID, query string) []map[string]any {
	t.Helper()
	st, out := u.do("GET", "/v1/conversations/"+convID+"/messages?"+query, nil)
	if st != 200 {
		t.Fatalf("messages: %d %v", st, out)
	}
	var ms []map[string]any
	for _, m := range out["messages"].([]any) {
		ms = append(ms, m.(map[string]any))
	}
	return ms
}

func (u user) upload(t *testing.T, convID, query string, data []byte, headers map[string]string) (int, map[string]any) {
	t.Helper()
	req, _ := http.NewRequest("POST", server.URL+"/v1/conversations/"+convID+"/attachments?"+query, bytes.NewReader(data))
	req.Header.Set("Authorization", "Bearer "+u.token)
	req.Header.Set("Content-Type", "application/octet-stream")
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	var out map[string]any
	_ = json.NewDecoder(res.Body).Decode(&out)
	return res.StatusCode, out
}

func (u user) download(t *testing.T, path string) (int, http.Header, []byte) {
	t.Helper()
	req, _ := http.NewRequest("GET", server.URL+path, nil)
	if u.client != nil && u.token != "" {
		req.Header.Set("Authorization", "Bearer "+u.token)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	b, _ := io.ReadAll(res.Body)
	return res.StatusCode, res.Header, b
}

func memberIDs(conv map[string]any) map[string]map[string]any {
	out := map[string]map[string]any{}
	for _, m := range conv["members"].([]any) {
		mm := m.(map[string]any)
		out[mm["account_id"].(string)] = mm
	}
	return out
}

func newGroup(t *testing.T, owner user, title string, members ...user) string {
	t.Helper()
	var names []string
	for _, m := range members {
		names = append(names, m.name)
	}
	st, out := owner.do("POST", "/v1/conversations", map[string]any{"kind": "group", "title": title, "usernames": names})
	if st != 201 {
		t.Fatalf("create group: %d %v", st, out)
	}
	id := out["id"].(string)
	for _, m := range members {
		if st, out := m.do("POST", "/v1/conversations/"+id+"/accept", nil); st != 200 {
			t.Fatalf("accept: %d %v", st, out)
		}
	}
	return id
}

// wsConn is a test WebSocket client collecting events.
type wsConn struct {
	t      *testing.T
	conn   *websocket.Conn
	events chan map[string]any
}

func dialWS(t *testing.T, token string) *wsConn {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	c, _, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(server.URL, "http")+"/v1/ws", nil)
	if err != nil {
		t.Fatal(err)
	}
	_ = c.Write(ctx, websocket.MessageText, []byte(`{"type":"auth","token":"`+token+`"}`))
	w := &wsConn{t: t, conn: c, events: make(chan map[string]any, 256)}
	ready := make(chan struct{})
	go func() {
		for {
			_, data, err := c.Read(context.Background())
			if err != nil {
				close(w.events)
				return
			}
			var m map[string]any
			_ = json.Unmarshal(data, &m)
			if m["type"] == "ready" {
				close(ready)
				continue
			}
			w.events <- m
		}
	}()
	select {
	case <-ready:
	case <-time.After(5 * time.Second):
		t.Fatal("websocket not ready")
	}
	t.Cleanup(func() { c.CloseNow() })
	return w
}

func (w *wsConn) write(v any) {
	b, _ := json.Marshal(v)
	_ = w.conn.Write(context.Background(), websocket.MessageText, b)
}

// waitFor returns the first event matching pred within timeout (nil if none).
func (w *wsConn) waitFor(timeout time.Duration, pred func(map[string]any) bool) map[string]any {
	deadline := time.After(timeout)
	for {
		select {
		case e, ok := <-w.events:
			if !ok {
				return nil
			}
			if pred(e) {
				return e
			}
		case <-deadline:
			return nil
		}
	}
}

func isType(typ, conv string) func(map[string]any) bool {
	return func(e map[string]any) bool { return e["type"] == typ && e["conversation_id"] == conv }
}

// --- Milestone 1: groups ---

func TestGroups(t *testing.T) {
	owner, ann, ben, cat, outsider := newUser(t, "go_"), newUser(t, "ga_"), newUser(t, "gb_"), newUser(t, "gc_"), newUser(t, "gx_")

	// Creation: owner active, invitees "requested" (invitation).
	st, g := owner.do("POST", "/v1/conversations", map[string]any{"kind": "group", "title": "  Trip planning  ", "usernames": []string{ann.name, "@" + ben.name, ann.name}})
	if st != 201 || g["title"] != "Trip planning" || g["my_role"] != "owner" || g["kind"] != "group" {
		t.Fatalf("create: %d %v", st, g)
	}
	id := g["id"].(string)
	ms := memberIDs(g)
	if len(ms) != 3 || ms[ann.id]["state"] != "requested" || ms[owner.id]["role"] != "owner" {
		t.Fatalf("members: %v", ms)
	}
	for _, bad := range []map[string]any{
		{"kind": "group", "title": "", "usernames": []string{ann.name}},
		{"kind": "group", "title": "x", "usernames": []string{}},
		{"kind": "group", "title": "x", "usernames": []string{"no_such_user_zz"}},
	} {
		if st, _ := owner.do("POST", "/v1/conversations", bad); st != 422 && st != 404 {
			t.Fatalf("invalid group accepted: %v → %d", bad, st)
		}
	}

	// Invitee sees the invitation and history from creation; outsider sees nothing.
	if _, c := ann.do("GET", "/v1/conversations/"+id, nil); c["my_state"] != "requested" {
		t.Fatalf("invitee state: %v", c)
	}
	if st, _ := outsider.do("GET", "/v1/conversations/"+id, nil); st != 404 {
		t.Fatalf("outsider must get 404, got %d", st)
	}
	if st, _ := outsider.send(id, "let me in", nil); st != 404 {
		t.Fatalf("outsider send must 404, got %d", st)
	}
	if ann.messages(t, id, "after_seq=0")[0]["type"] != "system" {
		t.Fatal("group_created system message missing")
	}
	// An invitee cannot act as a member before accepting.
	if st, _ := ann.do("PUT", "/v1/conversations/"+id+"/messages/1/reactions/"+url.PathEscape("👍"), nil); st != 403 {
		t.Fatalf("invitee reacting must be 403, got %d", st)
	}
	ann.do("POST", "/v1/conversations/"+id+"/accept", nil)
	ben.do("POST", "/v1/conversations/"+id+"/leave", nil) // declines

	// Real-time group messaging.
	annWS := dialWS(t, ann.token)
	if st, _ := owner.send(id, "hello group", nil); st != 201 {
		t.Fatalf("send: %d", st)
	}
	if e := annWS.waitFor(3*time.Second, isType("message.new", id)); e == nil {
		t.Fatal("group member did not receive message in real time")
	}

	// Permissions: members cannot rename, add, remove or promote.
	if st, _ := ann.do("PATCH", "/v1/conversations/"+id, map[string]any{"title": "Hijacked"}); st != 403 {
		t.Fatalf("member rename must be 403, got %d", st)
	}
	if st, _ := ann.do("POST", "/v1/conversations/"+id+"/members", map[string]any{"usernames": []string{cat.name}}); st != 403 {
		t.Fatalf("member add must be 403, got %d", st)
	}
	if st, _ := ann.do("DELETE", "/v1/conversations/"+id+"/members/"+owner.id, nil); st != 403 {
		t.Fatalf("member remove must be 403, got %d", st)
	}
	if st, _ := ann.do("PATCH", "/v1/conversations/"+id+"/members/"+ann.id, map[string]any{"role": "admin"}); st != 403 {
		t.Fatalf("self-promotion must be 403, got %d", st)
	}

	// Owner renames, adds Cat (who sees history only from when added), promotes Ann.
	if st, c := owner.do("PATCH", "/v1/conversations/"+id, map[string]any{"title": "Cape Town trip"}); st != 200 || c["title"] != "Cape Town trip" {
		t.Fatalf("rename: %d %v", st, c)
	}
	owner.send(id, "secret before cat", nil)
	if st, c := owner.do("POST", "/v1/conversations/"+id+"/members", map[string]any{"usernames": []string{cat.name}}); st != 200 || memberIDs(c)[cat.id]["state"] != "requested" {
		t.Fatalf("add: %d %v", st, c)
	}
	catMsgs := cat.messages(t, id, "after_seq=0")
	for _, m := range catMsgs {
		if strings.Contains(decodePayload(t, m["payload"]), "secret before cat") {
			t.Fatal("new member can read history from before they joined")
		}
	}
	if len(catMsgs) != 1 || catMsgs[0]["type"] != "system" {
		t.Fatalf("new member should see only the 'added' event, got %d messages", len(catMsgs))
	}
	if st, _ := owner.do("PATCH", "/v1/conversations/"+id+"/members/"+ann.id, map[string]any{"role": "admin"}); st != 200 {
		t.Fatalf("promote: %d", st)
	}
	// Admin Ann can remove Cat; Ann cannot remove the owner.
	cat.do("POST", "/v1/conversations/"+id+"/accept", nil)
	if st, _ := ann.do("DELETE", "/v1/conversations/"+id+"/members/"+owner.id, nil); st != 403 {
		t.Fatalf("admin removing owner must be 403, got %d", st)
	}
	if st, _ := ann.do("DELETE", "/v1/conversations/"+id+"/members/"+cat.id, nil); st != 204 {
		t.Fatalf("admin remove: %d", st)
	}
	if st, _ := cat.do("GET", "/v1/conversations/"+id+"/messages", nil); st != 404 {
		t.Fatalf("removed member must lose access, got %d", st)
	}
	if st, _ := cat.send(id, "still here?", nil); st != 404 {
		t.Fatalf("removed member must not send, got %d", st)
	}
	// History can still name the removed member, but they are not a member any more.
	_, after := ann.do("GET", "/v1/conversations/"+id, nil)
	if _, still := memberIDs(after)[cat.id]; still {
		t.Fatal("removed member still listed in members")
	}
	former, _ := after["former_members"].([]any)
	found := false
	for _, f := range former {
		fm := f.(map[string]any)
		if len(fm) != 2 {
			t.Fatalf("former_members must expose only id + display name: %v", fm)
		}
		found = found || fm["account_id"] == cat.id
	}
	if !found {
		t.Fatalf("removed member missing from former_members: %v", former)
	}

	// Owner leaves → ownership passes to admin Ann.
	if st, _ := owner.do("POST", "/v1/conversations/"+id+"/leave", nil); st != 204 {
		t.Fatalf("leave: %d", st)
	}
	_, c := ann.do("GET", "/v1/conversations/"+id, nil)
	if c["my_role"] != "owner" {
		t.Fatalf("ownership not transferred: %v", c["my_role"])
	}
	// Direct chats cannot be turned into groups.
	_, d := ann.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": outsider.name})
	if st, _ := ann.do("POST", "/v1/conversations/"+d["id"].(string)+"/members", map[string]any{"usernames": []string{cat.name}}); st != 422 {
		t.Fatalf("adding to a direct chat must be 422, got %d", st)
	}
}

// --- Milestone 2: replies and reactions ---

func TestRepliesAndReactions(t *testing.T) {
	a, b, late := newUser(t, "ra_"), newUser(t, "rb_"), newUser(t, "rl_")
	id := newGroup(t, a, "Replies", b)
	_, orig := a.send(id, "original message", nil)
	seq := orig["seq"]

	st, reply := b.send(id, "a reply", map[string]any{"reply_to_seq": seq})
	if st != 201 {
		t.Fatalf("reply: %d %v", st, reply)
	}
	rt := reply["reply_to"].(map[string]any)
	if rt["seq"] != seq || !strings.Contains(decodePayload(t, rt["payload"]), "original message") || rt["sender_id"] != a.id {
		t.Fatalf("reply preview wrong: %v", rt)
	}
	if st, _ := b.send(id, "bad reply", map[string]any{"reply_to_seq": 9999}); st != 422 {
		t.Fatalf("reply to missing message must be 422, got %d", st)
	}

	// A member added later sees the reply but not the original (preview redacted).
	a.do("POST", "/v1/conversations/"+id+"/members", map[string]any{"usernames": []string{late.name}})
	_, b2 := b.send(id, "reply after late joined", map[string]any{"reply_to_seq": seq})
	lateMsgs := late.messages(t, id, "after_seq=0")
	var seen map[string]any
	for _, m := range lateMsgs {
		if m["seq"] == b2["seq"] {
			seen = m
		}
	}
	if seen == nil || seen["reply_to"].(map[string]any)["unavailable"] != true || seen["reply_to"].(map[string]any)["payload"] != nil {
		t.Fatalf("late joiner must not see the quoted original: %v", seen)
	}

	// Reactions: add, duplicate is idempotent, counts and people, remove, invalid emoji.
	bWS := dialWS(t, b.token)
	path := func(e string) string {
		return "/v1/conversations/" + id + "/messages/" + jsonNum(seq) + "/reactions/" + url.PathEscape(e)
	}
	a.do("PUT", path("👍"), nil)
	a.do("PUT", path("👍"), nil)
	st, m := b.do("PUT", path("👍"), nil)
	if st != 200 {
		t.Fatalf("react: %d %v", st, m)
	}
	b.do("PUT", path("❤️"), nil)
	_, m = b.do("PUT", path("👍🏽"), nil)
	reacts := map[string]int{}
	for _, r := range m["reactions"].([]any) {
		rr := r.(map[string]any)
		reacts[rr["emoji"].(string)] = len(rr["account_ids"].([]any))
	}
	if reacts["👍"] != 2 || reacts["❤️"] != 1 || reacts["👍🏽"] != 1 {
		t.Fatalf("reaction counts wrong: %v", reacts)
	}
	if e := bWS.waitFor(3*time.Second, func(e map[string]any) bool { return e["type"] == "message.updated" && e["conversation_id"] == id }); e == nil {
		t.Fatal("reaction change not pushed in real time")
	}
	_, m = a.do("DELETE", path("👍"), nil)
	for _, r := range m["reactions"].([]any) {
		rr := r.(map[string]any)
		if rr["emoji"] == "👍" && len(rr["account_ids"].([]any)) != 1 {
			t.Fatalf("remove reaction failed: %v", rr)
		}
	}
	for _, bad := range []string{"hi", "👍 👍", "a👍", "<script>", strings.Repeat("😀", 11)} {
		if st, _ := a.do("PUT", path(bad), nil); st != 422 {
			t.Fatalf("emoji %q must be rejected, got %d", bad, st)
		}
	}
}

func jsonNum(v any) string {
	b, _ := json.Marshal(v)
	return string(b)
}

// --- Milestone 3: editing and deletion ---

func TestEditAndDelete(t *testing.T) {
	a, b, c := newUser(t, "ea_"), newUser(t, "eb_"), newUser(t, "ec_")
	id := newGroup(t, a, "Edits", b, c)
	_, m := b.send(id, "typo mesage", nil)
	seq := jsonNum(m["seq"])
	rev0 := m["rev"].(float64)
	cWS := dialWS(t, c.token)

	// Only the sender can edit; the result is marked edited and synced.
	editBody := map[string]any{"envelope": "plain-v0", "payload": payload("typo message")}
	if st, _ := a.do("PATCH", "/v1/conversations/"+id+"/messages/"+seq, editBody); st != 403 {
		t.Fatalf("editing someone else's message must be 403, got %d", st)
	}
	st, edited := b.do("PATCH", "/v1/conversations/"+id+"/messages/"+seq, editBody)
	if st != 200 || edited["edited_at"] == nil || !strings.Contains(decodePayload(t, edited["payload"]), "typo message") {
		t.Fatalf("edit: %d %v", st, edited)
	}
	if e := cWS.waitFor(3*time.Second, isType("message.updated", id)); e == nil {
		t.Fatal("edit not pushed in real time")
	}
	img, _ := json.Marshal(map[string]any{"v": 1, "type": "image", "text": "x"})
	if st, _ := b.do("PATCH", "/v1/conversations/"+id+"/messages/"+seq, map[string]any{"envelope": "plain-v0", "payload": img}); st != 422 {
		t.Fatalf("changing type by edit must be 422, got %d", st)
	}
	// Catch-up by rev returns the edited message.
	changed := c.messages(t, id, "changed_after_rev="+jsonNum(rev0))
	if len(changed) == 0 || changed[len(changed)-1]["edited_at"] == nil {
		t.Fatalf("changed_after_rev must include the edit: %v", changed)
	}

	// Members cannot delete others' messages; senders can; admins can moderate.
	if st, _ := c.do("DELETE", "/v1/conversations/"+id+"/messages/"+seq, nil); st != 403 {
		t.Fatalf("member deleting other's message must be 403, got %d", st)
	}
	st, del := b.do("DELETE", "/v1/conversations/"+id+"/messages/"+seq, nil)
	if st != 200 || del["deleted_at"] == nil || decodePayload(t, del["payload"]) != "" {
		t.Fatalf("delete: %d %v", st, del)
	}
	if st, again := b.do("DELETE", "/v1/conversations/"+id+"/messages/"+seq, nil); st != 200 || again["deleted_at"] == nil {
		t.Fatalf("repeat delete must be idempotent: %d", st)
	}
	if st, _ := b.do("PATCH", "/v1/conversations/"+id+"/messages/"+seq, editBody); st != 409 {
		t.Fatalf("editing a deleted message must be 409, got %d", st)
	}
	// A reply to the deleted message shows it as deleted; new replies to it are refused.
	if st, _ := c.send(id, "replying to deleted", map[string]any{"reply_to_seq": m["seq"]}); st != 422 {
		t.Fatalf("reply to deleted must be 422, got %d", st)
	}
	_, cm := c.send(id, "rude words", nil)
	if st, _ := a.do("DELETE", "/v1/conversations/"+id+"/messages/"+jsonNum(cm["seq"]), nil); st != 200 {
		t.Fatalf("admin moderation delete: %d", st)
	}

	// Audit: who/when recorded, content not retained anywhere.
	var edits, deletes int
	_ = testPool.QueryRow(context.Background(), `SELECT count(*) FILTER (WHERE action='edit'), count(*) FILTER (WHERE action='delete')
		FROM message_audit WHERE conversation_id = $1`, id).Scan(&edits, &deletes)
	if edits != 1 || deletes != 2 {
		t.Fatalf("audit rows: edits=%d deletes=%d", edits, deletes)
	}
	var leftover int
	_ = testPool.QueryRow(context.Background(), `SELECT count(*) FROM messages WHERE conversation_id = $1 AND deleted_at IS NOT NULL
		AND (octet_length(payload) > 0 OR search_text IS NOT NULL)`, id).Scan(&leftover)
	if leftover != 0 {
		t.Fatal("deleted message content retained")
	}
	if strings.Contains(logBuf.String(), "typo mesage") || strings.Contains(logBuf.String(), "rude words") {
		t.Fatal("message content leaked into logs")
	}
}

// --- Milestone 4: typing and read receipts ---

func TestTypingIndicators(t *testing.T) {
	a, b, outsider := newUser(t, "ta_"), newUser(t, "tb_"), newUser(t, "tx_")
	_, conv := a.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": b.name})
	id := conv["id"].(string)
	b.do("POST", "/v1/conversations/"+id+"/accept", nil)
	aWS, bWS := dialWS(t, a.token), dialWS(t, b.token)

	aWS.write(map[string]any{"type": "typing", "conversation_id": id, "state": "start"})
	e := bWS.waitFor(3*time.Second, isType("typing", id))
	if e == nil || e["state"] != "start" || e["account_id"] != a.id {
		t.Fatalf("typing start not relayed: %v", e)
	}
	aWS.write(map[string]any{"type": "typing", "conversation_id": id, "state": "stop"})
	if e := bWS.waitFor(3*time.Second, isType("typing", id)); e == nil || e["state"] != "stop" {
		t.Fatalf("typing stop not relayed: %v", e)
	}
	// Outsiders cannot inject typing events.
	xWS := dialWS(t, outsider.token)
	xWS.write(map[string]any{"type": "typing", "conversation_id": id, "state": "start"})
	if e := bWS.waitFor(700*time.Millisecond, isType("typing", id)); e != nil {
		t.Fatalf("non-member typing must be ignored: %v", e)
	}
	// Disconnecting while typing clears the indicator.
	time.Sleep(1100 * time.Millisecond)
	aWS.write(map[string]any{"type": "typing", "conversation_id": id, "state": "start"})
	if e := bWS.waitFor(3*time.Second, isType("typing", id)); e == nil || e["state"] != "start" {
		t.Fatal("second typing start not relayed")
	}
	aWS.conn.CloseNow()
	if e := bWS.waitFor(3*time.Second, isType("typing", id)); e == nil || e["state"] != "stop" {
		t.Fatalf("disconnect must send typing stop: %v", e)
	}
	// Typing is never stored as a message.
	if n := len(b.messages(t, id, "after_seq=0")); n != 0 {
		t.Fatalf("typing created %d messages", n)
	}
}

func TestReadReceipts(t *testing.T) {
	a, b, c := newUser(t, "pa_"), newUser(t, "pb_"), newUser(t, "pc_")
	for _, u := range []user{a, b, c} { // new accounts start with receipts off (privacy default)
		u.do("PATCH", "/v1/me", map[string]any{"read_receipts": true})
	}

	// Message request: no read receipt may leak before acceptance.
	_, conv := a.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": b.name})
	id := conv["id"].(string)
	_, m := a.send(id, "hi", nil)
	aWS := dialWS(t, a.token)
	b.do("POST", "/v1/conversations/"+id+"/ack", map[string]any{"up_to_seq": m["seq"]})
	if st, out := b.do("POST", "/v1/conversations/"+id+"/read", map[string]any{"up_to_seq": m["seq"]}); st != 200 || out["read_seq"].(float64) != 0 {
		t.Fatalf("read while request pending must not record: %d %v", st, out)
	}
	if e := aWS.waitFor(700*time.Millisecond, isType("read.update", id)); e != nil {
		t.Fatalf("read receipt leaked for pending request: %v", e)
	}
	// Delivery is not read: after ack, the sender sees delivered but read_seq 0.
	_, cv := a.do("GET", "/v1/conversations/"+id, nil)
	if bm := memberIDs(cv)[b.id]; bm["delivered_seq"].(float64) != 1 || bm["read_seq"].(float64) != 0 {
		t.Fatalf("delivered vs read wrong: %v", bm)
	}
	b.do("POST", "/v1/conversations/"+id+"/accept", nil)
	if _, cv := b.do("GET", "/v1/conversations/"+id, nil); cv["unread_count"].(float64) != 1 {
		t.Fatalf("unread_count: %v", cv["unread_count"])
	}
	b.do("POST", "/v1/conversations/"+id+"/read", map[string]any{"up_to_seq": 99}) // clamped to head
	e := aWS.waitFor(3*time.Second, isType("read.update", id))
	if e == nil || e["read_seq"].(float64) != 1 || e["account_id"] != b.id {
		t.Fatalf("read.update: %v", e)
	}
	if _, cv := b.do("GET", "/v1/conversations/"+id, nil); cv["unread_count"].(float64) != 0 {
		t.Fatalf("unread_count after read: %v", cv["unread_count"])
	}

	// Groups: per-person read state.
	gid := newGroup(t, a, "Receipts", b, c)
	_, gm := a.send(gid, "group msg", nil)
	b.do("POST", "/v1/conversations/"+gid+"/read", map[string]any{"up_to_seq": gm["seq"]})
	_, g := a.do("GET", "/v1/conversations/"+gid, nil)
	ms := memberIDs(g)
	if ms[b.id]["read_seq"] != gm["seq"] || ms[c.id]["read_seq"].(float64) >= gm["seq"].(float64) {
		t.Fatalf("group read state wrong: b=%v c=%v", ms[b.id]["read_seq"], ms[c.id]["read_seq"])
	}
}

// --- Milestones 5 & 6: attachments and voice notes ---

func testPNG(w, h int) []byte {
	img := image.NewNRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			img.Set(x, y, color.NRGBA{uint8(x), uint8(y), 128, 255})
		}
	}
	var buf bytes.Buffer
	_ = png.Encode(&buf, img)
	return buf.Bytes()
}

// jpegWithGPS returns a JPEG carrying an EXIF segment with a recognisable marker.
func jpegWithGPS() []byte {
	var buf bytes.Buffer
	_ = jpeg.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 40, 30)), nil)
	b := buf.Bytes()
	exif := append([]byte("Exif\x00\x00II*\x00\x08\x00\x00\x00\x00\x00"), []byte("GPS-SECRET-LOCATION")...)
	seg := append([]byte{0xFF, 0xE1, byte((len(exif) + 2) >> 8), byte(len(exif) + 2)}, exif...)
	return append(append(append([]byte{}, b[:2]...), seg...), b[2:]...)
}

func TestAttachments(t *testing.T) {
	a, b, outsider := newUser(t, "aa_"), newUser(t, "ab_"), newUser(t, "ax_")
	_, conv := a.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": b.name})
	id := conv["id"].(string)

	// Image: validated, re-encoded (metadata stripped), preview generated.
	st, att := a.upload(t, id, "kind=image", jpegWithGPS(), nil)
	if st != 201 || att["mime"] != "image/jpeg" || att["has_preview"] != true || att["width"].(float64) != 40 {
		t.Fatalf("image upload: %d %v", st, att)
	}
	attID := att["id"].(string)
	// Before it is sent, only the uploader can fetch it.
	if st, _, _ := b.download(t, "/v1/attachments/"+attID); st != 404 {
		t.Fatalf("unsent attachment visible to others: %d", st)
	}
	st, hdr, body := a.download(t, "/v1/attachments/"+attID)
	if st != 200 || bytes.Contains(body, []byte("GPS-SECRET-LOCATION")) || hdr.Get("X-Content-Type-Options") != "nosniff" {
		t.Fatalf("download: %d, metadata stripped=%v", st, !bytes.Contains(body, []byte("GPS-SECRET")))
	}
	if st, m := a.sendContent(id, map[string]any{"v": 1, "type": "image", "text": "beach"}, map[string]any{"attachment_id": attID}); st != 201 || m["attachment"].(map[string]any)["id"] != attID {
		t.Fatalf("send image: %d %v", st, m)
	}
	// Re-using the attachment in a second message is refused.
	if st, _ := a.sendContent(id, map[string]any{"v": 1, "type": "image"}, map[string]any{"attachment_id": attID}); st != 422 {
		t.Fatalf("attachment reuse must be 422, got %d", st)
	}
	if st, h, pv := b.download(t, "/v1/attachments/"+attID+"/preview"); st != 200 || h.Get("Content-Type") != "image/jpeg" || len(pv) == 0 {
		t.Fatalf("member preview download: %d", st)
	}
	if st, _, _ := outsider.download(t, "/v1/attachments/"+attID); st != 404 {
		t.Fatalf("non-member download must 404, got %d", st)
	}
	if st, _, _ := (user{}).download(t, "/v1/attachments/"+attID); st != 401 {
		t.Fatalf("anonymous download must 401, got %d", st)
	}
	if st, _ := outsider.upload(t, id, "kind=image", testPNG(10, 10), nil); st != 404 {
		t.Fatalf("non-member upload must 404, got %d", st)
	}

	// Content validation beats claimed type and name.
	if st, _ := a.upload(t, id, "kind=image", []byte("<html><script>alert(1)</script></html>"), nil); st != 415 {
		t.Fatalf("fake image must be 415, got %d", st)
	}
	if st, _ := a.upload(t, id, "kind=file", append([]byte("MZ\x90\x00"), make([]byte, 100)...), map[string]string{"X-Pingo-Filename": "invoice.pdf"}); st != 415 {
		t.Fatalf("executable disguised as pdf must be 415, got %d", st)
	}
	st, doc := a.upload(t, id, "kind=file", []byte("%PDF-1.7\n%test\n"), map[string]string{"X-Pingo-Filename": url.PathEscape("../../etc/Quarterly report")})
	if st != 201 || doc["mime"] != "application/pdf" || doc["filename"] != "Quarterly report.pdf" {
		t.Fatalf("pdf upload: %d %v", st, doc)
	}
	a.sendContent(id, map[string]any{"v": 1, "type": "file"}, map[string]any{"attachment_id": doc["id"]})
	if _, h, _ := b.download(t, "/v1/attachments/"+doc["id"].(string)); !strings.HasPrefix(h.Get("Content-Disposition"), "attachment;") {
		t.Fatalf("documents must download as attachments: %q", h.Get("Content-Disposition"))
	}
	if st, _ := a.upload(t, id, "kind=image", make([]byte, 50<<20+1), nil); st != 413 { // photos: 50 MiB limit (original quality)
		t.Fatalf("oversized upload must be 413, got %d", st)
	}
	if st, _ := a.sendContent(id, map[string]any{"v": 1, "type": "voice"}, map[string]any{"attachment_id": doc["id"]}); st != 422 {
		t.Fatalf("attachment kind mismatch must be 422, got %d", st)
	}

	// Voice notes.
	webm := append([]byte{0x1A, 0x45, 0xDF, 0xA3}, make([]byte, 400)...)
	if st, _ := a.upload(t, id, "kind=voice", webm, nil); st != 422 {
		t.Fatalf("voice without duration must be 422, got %d", st)
	}
	if st, _ := a.upload(t, id, "kind=voice", []byte("definitely not audio, just text....."), map[string]string{"X-Pingo-Duration-Ms": "3000"}); st != 415 {
		t.Fatalf("invalid audio must be 415, got %d", st)
	}
	st, v := a.upload(t, id, "kind=voice", webm, map[string]string{"X-Pingo-Duration-Ms": "3200"})
	if st != 201 || v["mime"] != "audio/webm" || v["duration_ms"].(float64) != 3200 {
		t.Fatalf("voice upload: %d %v", st, v)
	}
	_, vm := a.sendContent(id, map[string]any{"v": 1, "type": "voice"}, map[string]any{"attachment_id": v["id"]})
	if st, _, data := b.download(t, "/v1/attachments/"+v["id"].(string)); st != 200 || !bytes.Equal(data, webm) {
		t.Fatalf("voice download: %d", st)
	}
	// Deleting the message erases the attachment for everyone.
	a.do("DELETE", "/v1/conversations/"+id+"/messages/"+jsonNum(vm["seq"]), nil)
	if st, _, _ := b.download(t, "/v1/attachments/"+v["id"].(string)); st != 404 {
		t.Fatalf("deleted voice note must be gone, got %d", st)
	}

	// Group photo: admins only.
	g := newGroup(t, a, "Photos", b)
	if st, _ := b.upload(t, g, "kind=image&purpose=avatar", testPNG(64, 64), nil); st != 403 {
		t.Fatalf("member avatar upload must be 403, got %d", st)
	}
	_, av := a.upload(t, g, "kind=image&purpose=avatar", testPNG(64, 64), nil)
	if st, c := a.do("PATCH", "/v1/conversations/"+g, map[string]any{"avatar_attachment_id": av["id"]}); st != 200 || c["avatar_attachment_id"] != av["id"] {
		t.Fatalf("set group photo: %d %v", st, c)
	}
	if st, _, _ := b.download(t, "/v1/attachments/"+av["id"].(string)+"/preview"); st != 200 {
		t.Fatalf("member must see group photo: %d", st)
	}
}

// --- Milestone 7: search ---

func TestMessageSearch(t *testing.T) {
	a, b, outsider := newUser(t, "sa_"), newUser(t, "sb_"), newUser(t, "sx_")
	_, conv := a.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": b.name})
	id := conv["id"].(string)
	_, other := outsider.do("POST", "/v1/conversations", map[string]any{"kind": "direct", "username": b.name})
	a.send(id, "Dinner at Nando's on Friday?", nil)
	_, m2 := b.send(id, "friday works, 7pm", nil)
	a.send(id, "100% sure? use_underscores", nil)
	outsider.send(other["id"].(string), "friday secret plans", nil)

	search := func(u user, conv, q string) (int, []map[string]any) {
		st, out := u.do("POST", "/v1/conversations/"+conv+"/search", map[string]any{"query": q})
		var ms []map[string]any
		if list, ok := out["messages"].([]any); ok {
			for _, m := range list {
				ms = append(ms, m.(map[string]any))
			}
		}
		return st, ms
	}
	st, res := search(a, id, "FRIDAY")
	if st != 200 || len(res) != 2 || res[0]["seq"] != m2["seq"] {
		t.Fatalf("search: %d, %d results", st, len(res))
	}
	for _, m := range res {
		if strings.Contains(decodePayload(t, m["payload"]), "secret plans") {
			t.Fatal("search leaked another conversation's message")
		}
	}
	if _, res := search(a, id, "100%"); len(res) != 1 {
		t.Fatalf("literal %% must match exactly one, got %d", len(res))
	}
	if _, res := search(a, id, "e_u"); len(res) != 1 {
		t.Fatalf("literal _ must be escaped, got %d", len(res))
	}
	if st, _ := search(outsider, id, "friday"); st != 404 {
		t.Fatalf("non-member search must 404, got %d", st)
	}
	if st, _ := search(a, id, "x"); st != 422 {
		t.Fatalf("1-char query must be 422, got %d", st)
	}
	b.do("DELETE", "/v1/conversations/"+id+"/messages/"+jsonNum(m2["seq"]), nil)
	if _, res := search(a, id, "friday"); len(res) != 1 {
		t.Fatalf("deleted messages must not be searchable, got %d", len(res))
	}
	if strings.Contains(logBuf.String(), "FRIDAY") {
		t.Fatal("search query leaked into logs")
	}
}
