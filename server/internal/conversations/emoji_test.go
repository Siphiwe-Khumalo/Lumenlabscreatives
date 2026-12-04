package conversations

import "testing"

func TestValidEmoji(t *testing.T) {
	for _, ok := range []string{"👍", "❤️", "😂", "👍🏽", "👨‍👩‍👧", "🇿🇦", "1️⃣", "🏳️‍🌈", "✅", "🙏"} {
		if !ValidEmoji(ok) {
			t.Errorf("%q should be valid", ok)
		}
	}
	for _, bad := range []string{"", "a", "ok", "1", "👍 ", " 👍", "hi👍", "<b>", "‍", "中", "👍\n"} {
		if ValidEmoji(bad) {
			t.Errorf("%q should be invalid", bad)
		}
	}
}

func TestParsePlain(t *testing.T) {
	for _, bad := range []string{`not json`, `{"v":2,"type":"text","text":"x"}`, `{"v":1,"type":"text","text":"   "}`, `{"v":1,"type":"script"}`} {
		if _, _, err := parsePlain([]byte(bad)); err == nil {
			t.Errorf("%s accepted", bad)
		}
	}
	if typ, text, err := parsePlain([]byte(`{"v":1,"type":"image","text":"cap"}`)); err != nil || typ != "image" || text != "cap" {
		t.Errorf("image caption: %s %s %v", typ, text, err)
	}
}
