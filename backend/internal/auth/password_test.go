package auth

import (
	"regexp"
	"testing"
)

func TestPasswordRoundTrip(t *testing.T) {
	h := HashPassword("hanami123")
	if !CheckPassword(h, "hanami123") {
		t.Fatal("correct password rejected")
	}
	if CheckPassword(h, "hanami124") {
		t.Fatal("wrong password accepted")
	}
	if CheckPassword("garbage", "hanami123") {
		t.Fatal("malformed hash accepted")
	}
}

func TestNewCode(t *testing.T) {
	re := regexp.MustCompile(`^\d{6}$`)
	for range 100 {
		if c := NewCode(); !re.MatchString(c) {
			t.Fatalf("NewCode() = %q, want 6 digits", c)
		}
	}
}
