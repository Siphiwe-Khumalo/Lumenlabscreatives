package app_test

import (
	"testing"
)

func commMembers(t *testing.T, u user, id string) map[string]map[string]any {
	t.Helper()
	st, out := u.do("GET", "/v1/communities/"+id+"/members", nil)
	if st != 200 {
		t.Fatalf("members: %d %v", st, out)
	}
	m := map[string]map[string]any{}
	for _, x := range out["members"].([]any) {
		xm := x.(map[string]any)
		m[xm["user"].(map[string]any)["id"].(string)] = xm
	}
	return m
}

func channel(c map[string]any, name string) string {
	for _, ch := range c["channels"].([]any) {
		chm := ch.(map[string]any)
		if chm["name"] == name {
			return chm["conversation_id"].(string)
		}
	}
	return ""
}

func TestCommunities(t *testing.T) {
	owner, mod, member, outsider := newUser(t, "co_"), newUser(t, "cm_"), newUser(t, "cb_"), newUser(t, "cx_")
	h := uniq("hikers")
	st, c := owner.do("POST", "/v1/communities", map[string]any{"handle": h, "name": "Cape Hikers", "description": "Weekend trails", "visibility": "public"})
	if st != 201 || c["my_role"] != "owner" || len(c["channels"].([]any)) != 3 { // board, announcements, general
		t.Fatalf("create: %d %v", st, c)
	}
	id := c["id"].(string)
	general, ann := channel(c, "general"), channel(c, "announcements")
	if st, _ := owner.do("POST", "/v1/communities", map[string]any{"handle": h, "name": "Dup", "visibility": "public"}); st != 409 {
		t.Fatalf("duplicate handle: %d", st)
	}

	// Discovery: public only, by name.
	_, d := outsider.do("POST", "/v1/communities/discover", map[string]any{"query": "cape hik"})
	if len(d["communities"].([]any)) == 0 {
		t.Fatal("public community not discoverable")
	}
	// Channels are not in the chat list.
	_, chats := owner.do("GET", "/v1/conversations", nil)
	for _, cv := range chats["conversations"].([]any) {
		if cv.(map[string]any)["kind"] == "channel" {
			t.Fatal("channel leaked into the chat list")
		}
	}

	// Owner posts before anyone joins; joiners see full history.
	if st, out := owner.send(general, "Welcome!", nil); st != 201 {
		t.Fatalf("owner post: %d %v", st, out)
	}
	for _, u := range []user{mod, member} {
		if st, out := u.do("POST", "/v1/communities/"+id+"/join", nil); st != 200 || out["my_state"] != "active" {
			t.Fatalf("join: %d %v", st, out)
		}
	}
	if ms := member.messages(t, general, "after_seq=0"); len(ms) != 1 {
		t.Fatalf("new member should see channel history, got %d", len(ms))
	}
	// Announcements: members can't post, owner can.
	if st, _ := member.send(ann, "hi all", nil); st != 403 {
		t.Fatalf("member posted in announcements: %d", st)
	}
	if st, _ := owner.send(ann, "Trail closed Sunday", nil); st != 201 {
		t.Fatal("owner can't post announcement")
	}
	// Non-members can't read channels.
	if st, _ := outsider.do("GET", "/v1/conversations/"+general+"/messages", nil); st != 404 {
		t.Fatalf("outsider read channel: %d", st)
	}

	// Roles: owner makes mod a moderator; moderator can't make admins; member can't moderate.
	if st, out := owner.do("POST", "/v1/communities/"+id+"/members/"+mod.id, map[string]any{"action": "role:moderator"}); st != 204 {
		t.Fatalf("promote: %d %v", st, out)
	}
	if st, _ := mod.do("POST", "/v1/communities/"+id+"/members/"+member.id, map[string]any{"action": "role:admin"}); st != 403 {
		t.Fatalf("moderator appointed an admin: %d", st)
	}
	if st, _ := member.do("POST", "/v1/communities/"+id+"/members/"+mod.id, map[string]any{"action": "remove"}); st != 403 {
		t.Fatalf("member removed a moderator: %d", st)
	}
	// Moderator deletes a member's message in a channel.
	_, msg := member.send(general, "spam spam", nil)
	seq := jsonNum(msg["seq"])
	if st, _ := mod.do("DELETE", "/v1/conversations/"+general+"/messages/"+seq, nil); st != 200 {
		t.Fatalf("moderator delete: %d", st)
	}

	// Reports: member reports, moderator sees and resolves.
	if st, _ := member.do("POST", "/v1/communities/"+id+"/reports", map[string]any{"target_kind": "message", "conversation_id": general, "seq": 1, "reason": "rude"}); st != 204 {
		t.Fatalf("report: %d", st)
	}
	_, rs := mod.do("GET", "/v1/communities/"+id+"/reports", nil)
	reports := rs["reports"].([]any)
	if len(reports) != 1 {
		t.Fatalf("reports: %v", rs)
	}
	if st, _ := member.do("GET", "/v1/communities/"+id+"/reports", nil); st != 403 {
		t.Fatal("member saw the report queue")
	}
	rid := reports[0].(map[string]any)["id"].(string)
	if st, _ := mod.do("POST", "/v1/communities/"+id+"/reports/"+rid, map[string]any{"outcome": "dismissed"}); st != 204 {
		t.Fatal("resolve report")
	}

	// Ban: moderators can't, admins/owner can; banned member loses access and can't rejoin.
	if st, _ := mod.do("POST", "/v1/communities/"+id+"/members/"+member.id, map[string]any{"action": "ban"}); st != 403 {
		t.Fatalf("moderator banned: %d", st)
	}
	if st, _ := owner.do("POST", "/v1/communities/"+id+"/members/"+member.id, map[string]any{"action": "ban"}); st != 204 {
		t.Fatal("ban")
	}
	if st, _ := member.do("GET", "/v1/conversations/"+general+"/messages", nil); st != 404 {
		t.Fatal("banned member still reads channel")
	}
	if st, _ := member.do("POST", "/v1/communities/"+id+"/join", nil); st != 404 {
		t.Fatalf("banned member rejoined: %d", st)
	}
	if _, ok := commMembers(t, owner, id)[member.id]; ok {
		t.Fatal("banned member listed")
	}

	// Private community: invisible, invite-only; invite code works.
	_, pc := owner.do("POST", "/v1/communities", map[string]any{"handle": uniq("inner"), "name": "Inner circle", "visibility": "private"})
	pid := pc["id"].(string)
	if st, _ := outsider.do("GET", "/v1/communities/"+pid, nil); st != 404 {
		t.Fatal("private community visible to outsider")
	}
	_, dd := outsider.do("POST", "/v1/communities/discover", map[string]any{"query": "inner"})
	if len(dd["communities"].([]any)) != 0 {
		t.Fatal("private community discoverable")
	}
	if st, _ := outsider.do("POST", "/v1/communities/"+pid+"/join", nil); st != 404 {
		t.Fatal("joined private without invite")
	}
	_, inv := owner.do("POST", "/v1/communities/"+pid+"/invites", nil)
	if st, out := outsider.do("POST", "/v1/communities/"+pid+"/join", map[string]any{"invite": inv["code"]}); st != 200 || out["my_state"] != "active" {
		t.Fatalf("invite join: %d %v", st, out)
	}

	// Request-to-join community needs approval.
	_, rc := owner.do("POST", "/v1/communities", map[string]any{"handle": uniq("book"), "name": "Book club", "visibility": "public", "join_mode": "request"})
	rid2 := rc["id"].(string)
	_, j := mod.do("POST", "/v1/communities/"+rid2+"/join", nil)
	if j["my_state"] != "requested" {
		t.Fatalf("expected request: %v", j)
	}
	if st, _ := owner.do("POST", "/v1/communities/"+rid2+"/members/"+mod.id, map[string]any{"action": "approve"}); st != 204 {
		t.Fatal("approve")
	}
	if commMembers(t, owner, rid2)[mod.id]["state"] != "active" {
		t.Fatal("approved member not active")
	}
	// Leave; owner can't leave.
	if st, _ := mod.do("POST", "/v1/communities/"+rid2+"/leave", nil); st != 204 {
		t.Fatal("leave")
	}
	if st, _ := owner.do("POST", "/v1/communities/"+rid2+"/leave", nil); st != 422 {
		t.Fatal("owner left")
	}
}
