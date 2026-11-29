package httpapi

import (
	"bytes"
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
	"testing"
	"time"

	"kotobana/backend/internal/auth"
	"kotobana/backend/internal/database"
)

type callFunc func(method, path, token string, body any, want int) any

var uuidRe = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)

type sentMail struct{ To, Subject, Body string }

// newTestServer wipes the TEST_DATABASE_URL database and serves the API with a fake Google verifier
// and a mailer that delivers to the returned channel.
func newTestServer(t *testing.T) (*sql.DB, callFunc, <-chan sentMail) {
	t.Helper()
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set TEST_DATABASE_URL to a throwaway Postgres database (tables get wiped)")
	}
	db, err := database.Open(dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { db.Close() })
	if _, err := db.Exec(`TRUNCATE users CASCADE`); err != nil {
		t.Fatal(err)
	}
	mails := make(chan sentMail, 10)
	s := New(db, func(tok string) (auth.GoogleClaims, error) {
		if tok != "good" {
			return auth.GoogleClaims{}, errors.New("bad token")
		}
		return auth.GoogleClaims{Sub: "g-123", Email: "Rin@Example.com"}, nil
	}, func(to, subject, body string) error {
		mails <- sentMail{to, subject, body}
		return nil
	})
	ts := httptest.NewServer(s.Handler())
	t.Cleanup(ts.Close)

	call := func(method, path, token string, body any, want int) any {
		t.Helper()
		var rd io.Reader
		if body != nil {
			b, _ := json.Marshal(body)
			rd = bytes.NewReader(b)
		}
		req, _ := http.NewRequest(method, ts.URL+path, rd)
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		var out any
		json.NewDecoder(resp.Body).Decode(&out)
		if resp.StatusCode != want {
			t.Fatalf("%s %s: got %d %v, want %d", method, path, resp.StatusCode, out, want)
		}
		return out
	}
	return db, call, mails
}

// obj is the JSON object answer of a call.
func obj(v any) map[string]any { m, _ := v.(map[string]any); return m }

func userID(v any) string { return obj(obj(v)["user"])["id"].(string) }

// register makes an account and returns its token and user id.
func register(call callFunc, email string) (token, id string) {
	out := call("POST", "/auth/register", "", map[string]string{"email": email, "password": "hanami123"}, 201)
	return obj(out)["token"].(string), userID(out)
}

func TestAuthFlow(t *testing.T) {
	_, call, _ := newTestServer(t)

	creds := map[string]string{"email": "rin@example.com", "password": "hanami123"}
	id := userID(call("POST", "/auth/register", "", creds, 201))
	if !uuidRe.MatchString(id) {
		t.Fatalf("user id %q is not a UUID", id)
	}
	call("POST", "/auth/register", "", creds, 409)
	call("POST", "/auth/register", "", map[string]string{"email": "a@b.co", "password": "short"}, 400)
	call("POST", "/auth/register", "", map[string]string{"email": "not-an-email", "password": "hanami123"}, 400)

	call("POST", "/auth/login", "", map[string]string{"email": "rin@example.com", "password": "wrong-pass"}, 401)
	login := obj(call("POST", "/auth/login", "", map[string]string{"email": " RIN@example.com", "password": "hanami123"}, 200))
	tok := login["token"].(string)

	if me := obj(call("GET", "/me", tok, nil, 200)); me["email"] != "rin@example.com" || me["id"] != id {
		t.Fatalf("/me = %v", me)
	}

	call("POST", "/auth/google", "", map[string]string{"id_token": "bad"}, 401)
	// Same email as the password account: Google links to it instead of making a second user.
	if got := userID(call("POST", "/auth/google", "", map[string]string{"id_token": "good"}, 200)); got != id {
		t.Fatalf("google user id = %v, want %v", got, id)
	}
	if got := userID(call("POST", "/auth/google", "", map[string]string{"id_token": "good"}, 200)); got != id {
		t.Fatalf("second google sign-in id = %v, want %v", got, id)
	}

	call("POST", "/auth/logout", tok, nil, 204)
	call("GET", "/me", tok, nil, 401)
	call("GET", "/me", "", nil, 401)
}

func TestPurge(t *testing.T) {
	db, call, _ := newTestServer(t)
	_, id := register(call, "rin@example.com")
	if _, err := db.Exec(`
		INSERT INTO user_bookmarks (user_id, id, word_id, label_snapshot, created_at, client_updated_at, deleted_at) VALUES
		  ($1, gen_random_uuid(), 1, 'old', now(), now(), now() - interval '31 days'),
		  ($1, gen_random_uuid(), 2, 'recent', now(), now(), now() - interval '29 days')`, id); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(`INSERT INTO sessions (token_hash, user_id, expires_at) VALUES ('expired', $1, now() - interval '1 day')`, id); err != nil {
		t.Fatal(err)
	}
	if err := database.Purge(db); err != nil {
		t.Fatal(err)
	}
	var labels []string
	rows, err := db.Query(`SELECT label_snapshot FROM user_bookmarks`)
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var l string
		rows.Scan(&l)
		labels = append(labels, l)
	}
	if len(labels) != 1 || labels[0] != "recent" {
		t.Fatalf("bookmarks after purge = %v, want [recent]", labels)
	}
	var n int
	db.QueryRow(`SELECT count(*) FROM sessions WHERE token_hash = 'expired'`).Scan(&n)
	if n != 0 {
		t.Fatal("expired session survived purge")
	}
}

func TestDeleteAccount(t *testing.T) {
	db, call, _ := newTestServer(t)
	tok, id := register(call, "rin@example.com")
	if _, err := db.Exec(`INSERT INTO user_bookmarks (user_id, id, word_id, label_snapshot, created_at, client_updated_at)
		VALUES ($1, gen_random_uuid(), 1, 'neko', now(), now())`, id); err != nil {
		t.Fatal(err)
	}
	call("DELETE", "/me", "", nil, 401)
	call("DELETE", "/me", tok, nil, 204)
	call("GET", "/me", tok, nil, 401)
	var users, bookmarks int
	db.QueryRow(`SELECT (SELECT count(*) FROM users), (SELECT count(*) FROM user_bookmarks)`).Scan(&users, &bookmarks)
	if users != 0 || bookmarks != 0 {
		t.Fatalf("after delete: %d users, %d bookmarks", users, bookmarks)
	}
}

// An unknown email must cost as much as a wrong password, or login timing tells which emails exist.
func TestLoginTimingHidesUnknownEmail(t *testing.T) {
	_, call, _ := newTestServer(t)
	register(call, "rin@example.com")
	timed := func(email string) time.Duration {
		start := time.Now()
		call("POST", "/auth/login", "", map[string]string{"email": email, "password": "wrong-pass"}, 401)
		return time.Since(start)
	}
	known, unknown := timed("rin@example.com"), timed("nobody@example.com")
	if unknown < known/3 {
		t.Fatalf("unknown email answered in %v, wrong password in %v", unknown, known)
	}
}
