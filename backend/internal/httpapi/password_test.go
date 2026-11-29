package httpapi

import (
	"regexp"
	"testing"
	"time"
)

var codeRe = regexp.MustCompile(`\b\d{6}\b`)

// codeFor waits for the reset mail to email and returns the code in it.
func codeFor(t *testing.T, mails <-chan sentMail, email string) string {
	t.Helper()
	select {
	case m := <-mails:
		code := codeRe.FindString(m.Body)
		if m.To != email || code == "" {
			t.Fatalf("mail = %+v, want a 6-digit code to %s", m, email)
		}
		return code
	case <-time.After(2 * time.Second):
		t.Fatal("no reset mail sent")
		return ""
	}
}

func noMail(t *testing.T, mails <-chan sentMail) {
	t.Helper()
	select {
	case m := <-mails:
		t.Fatalf("unexpected mail %+v", m)
	case <-time.After(300 * time.Millisecond):
	}
}

func TestPasswordReset(t *testing.T) {
	_, call, mails := newTestServer(t)
	oldTok, id := register(call, "rin@example.com")

	call("POST", "/auth/password/forgot", "", map[string]string{"email": "  Rin@Example.com "}, 204)
	code := codeFor(t, mails, "rin@example.com")

	call("POST", "/auth/password/forgot", "", map[string]string{"email": "nobody@example.com"}, 204)
	noMail(t, mails)
	// A second request within 60 seconds sends nothing and keeps the first code valid.
	call("POST", "/auth/password/forgot", "", map[string]string{"email": "rin@example.com"}, 204)
	noMail(t, mails)
	call("POST", "/auth/password/forgot", "", map[string]string{"nope": "x"}, 400)

	wrong := "000000"
	if code == wrong {
		wrong = "111111"
	}
	reset := func(code, password string, want int) map[string]any {
		return obj(call("POST", "/auth/password/reset", "",
			map[string]string{"email": " RIN@example.com", "code": code, "password": password}, want))
	}
	if e := reset(wrong, "sakura456", 400)["error"]; e != "invalid_code" {
		t.Fatalf("wrong code error = %v", e)
	}
	if e := reset(code, "short", 400)["error"]; e != "weak_password" {
		t.Fatalf("short password error = %v", e)
	}

	out := reset(code, "sakura456", 200)
	newTok, _ := out["token"].(string)
	if newTok == "" || userID(out) != id {
		t.Fatalf("reset answer = %v", out)
	}
	call("GET", "/me", oldTok, nil, 401)
	call("GET", "/me", newTok, nil, 200)
	call("POST", "/auth/login", "", map[string]string{"email": "rin@example.com", "password": "sakura456"}, 200)
	call("POST", "/auth/login", "", map[string]string{"email": "rin@example.com", "password": "hanami123"}, 401)

	if e := reset(code, "another789", 400)["error"]; e != "invalid_code" {
		t.Fatalf("reused code error = %v", e)
	}
	if e := obj(call("POST", "/auth/password/reset", "",
		map[string]string{"email": "nobody@example.com", "code": code, "password": "sakura456"}, 400))["error"]; e != "invalid_code" {
		t.Fatalf("unknown email error = %v", e)
	}
}

func TestPasswordResetLockout(t *testing.T) {
	_, call, mails := newTestServer(t)
	register(call, "rin@example.com")
	call("POST", "/auth/password/forgot", "", map[string]string{"email": "rin@example.com"}, 204)
	code := codeFor(t, mails, "rin@example.com")

	wrong := "000000"
	if code == wrong {
		wrong = "111111"
	}
	body := func(c string) map[string]string {
		return map[string]string{"email": "rin@example.com", "code": c, "password": "sakura456"}
	}
	for range 5 {
		call("POST", "/auth/password/reset", "", body(wrong), 400)
	}
	call("POST", "/auth/password/reset", "", body(code), 400)
}

// Asking for a new code must not reset the failed attempts, or 5 guesses a minute become unlimited.
func TestPasswordResetResendKeepsLockout(t *testing.T) {
	db, call, mails := newTestServer(t)
	register(call, "rin@example.com")
	forgot := func() { call("POST", "/auth/password/forgot", "", map[string]string{"email": "rin@example.com"}, 204) }
	forgot()
	codeFor(t, mails, "rin@example.com")
	for range 5 {
		call("POST", "/auth/password/reset", "", map[string]string{"email": "rin@example.com", "code": "000000", "password": "sakura456"}, 400)
	}
	db.Exec(`UPDATE password_resets SET created_at = now() - interval '2 minutes'`)
	forgot()
	noMail(t, mails) // locked: no new code until the day is over

	// A day later the account may ask again, with fresh attempts.
	db.Exec(`UPDATE password_resets SET created_at = now() - interval '25 hours', window_start = now() - interval '25 hours'`)
	forgot()
	code := codeFor(t, mails, "rin@example.com")
	call("POST", "/auth/password/reset", "", map[string]string{"email": "rin@example.com", "code": code, "password": "sakura456"}, 200)
}

// At most 5 codes per account per day, so forgot cannot flood an inbox or the mail quota.
func TestPasswordResetDailyCap(t *testing.T) {
	db, call, mails := newTestServer(t)
	register(call, "rin@example.com")
	for i := range 6 {
		db.Exec(`UPDATE password_resets SET created_at = now() - interval '2 minutes'`)
		call("POST", "/auth/password/forgot", "", map[string]string{"email": "rin@example.com"}, 204)
		if i < 5 {
			codeFor(t, mails, "rin@example.com")
		} else {
			noMail(t, mails)
		}
	}
}
