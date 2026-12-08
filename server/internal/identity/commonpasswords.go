package identity

import "strings"

// commonPasswords: frequently breached passwords of 8+ characters (and shorter ones that
// people pad). Compared case-insensitively. Offline and dependency-free by design; it is a
// floor, not a substitute for a breached-password service.
var commonPasswords = func() map[string]struct{} {
	m := map[string]struct{}{}
	for _, p := range strings.Fields(`
password password1 password12 password123 password1234 passw0rd p@ssw0rd p@ssword password! pa$$word
12345678 123456789 1234567890 12345678910 11111111 00000000 87654321 123123123 12341234 1q2w3e4r 1q2w3e4r5t
1qaz2wsx qwertyui qwertyuiop qwerty12 qwerty123 qwerty1234 qwerty12345 asdfghjk asdfghjkl zxcvbnm1 zxcvbnm123
abcd1234 abc12345 abcdefgh abcdefg1 letmein1 letmein123 welcome1 welcome12 welcome123 admin123 administrator
iloveyou iloveyou1 iloveyou2 iloveyou123 sunshine sunshine1 princess princess1 football football1 baseball
basketball superman batman123 master123 monkey123 dragon123 shadow123 trustno1 whatever1 starwars
changeme changeme1 changeme123 default123 test1234 testing123 test12345 user1234 guest123 login123
football123 liverpool chelsea1 arsenal1 manutd123 kaizerchiefs orlandopirates mamelodi bafana1 springbok
pingo123 pingo1234 pingopingo pingo2026 pingo2025 pingouser
johannesburg capetown123 southafrica mzansi123 ubuntu123 soweto123 durban123 pretoria1
michael123 jessica123 daniel123 ashley123 nicole123 jordan123 thomas123 charlie123 hunter123 harley123
mustang1 corvette1 ferrari1 pokemon1 pokemon123 minecraft minecraft1 fortnite1 roblox123 naruto123
00000000 99999999 88888888 77777777 66666666 55555555 44444444 33333333 22222222 12121212 13131313
123456a 123456aa a1234567 a12345678 aa123456 aa12345678 abc123456 abcd12345 qq123456 qwe12345 zaq12wsx
`) {
		m[p] = struct{}{}
	}
	return m
}()

func isCommonPassword(pw string) bool {
	l := strings.ToLower(strings.TrimSpace(pw))
	if _, ok := commonPasswords[l]; ok {
		return true
	}
	// A single repeated character ("aaaaaaaa") or a plain run of digits.
	if len(l) > 0 && strings.Count(l, l[:1]) == len(l) {
		return true
	}
	return false
}
