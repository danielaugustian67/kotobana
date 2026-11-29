package httpapi

import (
	"net/http"
	"strings"
	"time"

	"kotobana/backend/internal/auth"
)

const sessionTTL = 30 * 24 * time.Hour

// issue creates a session and answers with its bearer token. Only the token's hash is stored.
func (s *Server) issue(w http.ResponseWriter, code int, u user) {
	tok := auth.NewToken()
	_, err := s.db.Exec(`INSERT INTO sessions(token_hash, user_id, expires_at) VALUES($1, $2, $3)`,
		auth.HashToken(tok), u.ID, time.Now().Add(sessionTTL))
	if err != nil {
		internal(w, err)
		return
	}
	writeJSON(w, code, map[string]any{"token": tok, "user": u})
}

// authUser resolves the request's bearer token to its user, returning the raw token too.
func (s *Server) authUser(r *http.Request) (user, string, bool) {
	tok, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	if !ok || tok == "" {
		return user{}, "", false
	}
	var u user
	err := s.db.QueryRow(`SELECT u.id::text, u.email FROM sessions s JOIN users u ON u.id = s.user_id
		WHERE s.token_hash = $1 AND s.expires_at > now()`, auth.HashToken(tok)).Scan(&u.ID, &u.Email)
	return u, tok, err == nil
}
