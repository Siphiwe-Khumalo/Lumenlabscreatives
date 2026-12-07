package calls

import (
	"crypto/hmac"
	"crypto/sha1"
	"encoding/base64"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"pingo/server/internal/auth"
)

func TestICEServersTURNCredentials(t *testing.T) {
	s := &Service{ice: ParseICE("stun:stun.example.org:3478", "turn:turn.example.org:3478?transport=udp, turns:turn.example.org:5349", "sekrit"), now: func() time.Time { return time.Unix(1000, 0) }}
	p := auth.Principal{AccountID: uuid.MustParse("00000000-0000-7000-8000-000000000001")}
	ice := s.ICEServers(p)
	if len(ice) != 2 || len(ice[1].URLs) != 2 {
		t.Fatalf("ice: %+v", ice)
	}
	turn := ice[1]
	if !strings.HasPrefix(turn.Username, "44200:") { // now + 12h, coturn REST format "<expiry>:<user>"
		t.Fatalf("username %q", turn.Username)
	}
	m := hmac.New(sha1.New, []byte("sekrit"))
	m.Write([]byte(turn.Username))
	if turn.Credential != base64.StdEncoding.EncodeToString(m.Sum(nil)) {
		t.Fatal("credential mismatch")
	}
	if got := (&Service{ice: ParseICE("", "turn:x", "")}).ICEServers(p); len(got) != 0 {
		t.Fatal("TURN without secret must not be offered")
	}
}
