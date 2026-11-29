package httpapi

import (
	"database/sql"
	"errors"
	"log"
	"net/http"
	"net/mail"
	"strings"

	"kotobana/backend/internal/auth"
	"kotobana/backend/internal/database"
)

type user struct {
	ID    string `json:"id"`
	Email string `json:"email"`
}

type credentials struct{ Email, Password string }

// dummyHash is checked when there is no password to check, so those logins take as long as real ones.
const dummyHash = "pbkdf2-sha256$600000$5ffa620763f87a8c2806ada8a9ff525a$d30635ad2d5400cefc3225453a26b0bc9055b86fc514df800645bb96f2413f22"

func (s *Server) register(w http.ResponseWriter, r *http.Request) {
	var in credentials
	if readJSON(w, r, &in) != nil {
		fail(w, http.StatusBadRequest, "bad_request")
		return
	}
	email, ok := normEmail(in.Email)
	if !ok {
		fail(w, http.StatusBadRequest, "invalid_email")
		return
	}
	if len(in.Password) < 8 || len(in.Password) > 128 {
		fail(w, http.StatusBadRequest, "weak_password")
		return
	}
	var id string
	err := s.db.QueryRow(`INSERT INTO users(email, password_hash) VALUES($1, $2) RETURNING id::text`,
		email, auth.HashPassword(in.Password)).Scan(&id)
	if database.IsUniqueViolation(err) {
		fail(w, http.StatusConflict, "email_exists")
		return
	}
	if err != nil {
		internal(w, err)
		return
	}
	s.issue(w, http.StatusCreated, user{id, email})
}

func (s *Server) login(w http.ResponseWriter, r *http.Request) {
	var in credentials
	if readJSON(w, r, &in) != nil {
		fail(w, http.StatusBadRequest, "bad_request")
		return
	}
	email := strings.ToLower(strings.TrimSpace(in.Email))
	var id string
	var hash sql.NullString
	err := s.db.QueryRow(`SELECT id::text, password_hash FROM users WHERE email = $1`, email).Scan(&id, &hash)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		internal(w, err)
		return
	}
	// Same answer, and the same PBKDF2 cost, for unknown email, Google-only account and wrong password.
	known := err == nil && hash.Valid
	stored := dummyHash
	if known {
		stored = hash.String
	}
	if !auth.CheckPassword(stored, in.Password) || !known {
		fail(w, http.StatusUnauthorized, "invalid_credentials")
		return
	}
	s.issue(w, http.StatusOK, user{id, email})
}

func (s *Server) google(w http.ResponseWriter, r *http.Request) {
	var in struct {
		IDToken string `json:"id_token"`
	}
	if readJSON(w, r, &in) != nil || in.IDToken == "" {
		fail(w, http.StatusBadRequest, "bad_request")
		return
	}
	c, err := s.verifyGoogle(in.IDToken)
	if err != nil {
		log.Printf("google token rejected: %v", err)
		fail(w, http.StatusUnauthorized, "invalid_google_token")
		return
	}
	email := strings.ToLower(c.Email)
	var id string
	err = s.db.QueryRow(`SELECT id::text FROM users WHERE google_sub = $1`, c.Sub).Scan(&id)
	if errors.Is(err, sql.ErrNoRows) {
		// New Google user: link to an email account with the same (Google-verified) address, else create one.
		err = s.db.QueryRow(`INSERT INTO users(email, google_sub) VALUES($1, $2)
			ON CONFLICT(email) DO UPDATE SET google_sub = excluded.google_sub WHERE users.google_sub IS NULL
			RETURNING id::text`, email, c.Sub).Scan(&id)
		if errors.Is(err, sql.ErrNoRows) {
			fail(w, http.StatusConflict, "email_linked_to_other_google")
			return
		}
	}
	if err != nil {
		internal(w, err)
		return
	}
	s.issue(w, http.StatusOK, user{id, email})
}

func (s *Server) me(w http.ResponseWriter, r *http.Request) {
	u, _, ok := s.authUser(r)
	if !ok {
		fail(w, http.StatusUnauthorized, "unauthorized")
		return
	}
	writeJSON(w, http.StatusOK, u)
}

// deleteMe deletes the account; sessions, reset codes and all synced data cascade with it.
func (s *Server) deleteMe(w http.ResponseWriter, r *http.Request) {
	u, _, ok := s.authUser(r)
	if !ok {
		fail(w, http.StatusUnauthorized, "unauthorized")
		return
	}
	if _, err := s.db.Exec(`DELETE FROM users WHERE id = $1`, u.ID); err != nil {
		internal(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) logout(w http.ResponseWriter, r *http.Request) {
	_, tok, ok := s.authUser(r)
	if !ok {
		fail(w, http.StatusUnauthorized, "unauthorized")
		return
	}
	if _, err := s.db.Exec(`DELETE FROM sessions WHERE token_hash = $1`, auth.HashToken(tok)); err != nil {
		internal(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func normEmail(s string) (string, bool) {
	s = strings.TrimSpace(s)
	a, err := mail.ParseAddress(s)
	if err != nil || a.Address != s {
		return "", false
	}
	return strings.ToLower(a.Address), true
}
