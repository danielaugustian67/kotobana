// Package httpapi is the backend's HTTP layer: routes, handlers and JSON responses.
package httpapi

import (
	"database/sql"
	"net/http"

	"kotobana/backend/internal/auth"
	"kotobana/backend/internal/mail"
)

type Server struct {
	db           *sql.DB
	verifyGoogle auth.GoogleVerifier
	sendMail     mail.Sender
}

func New(db *sql.DB, verifyGoogle auth.GoogleVerifier, sendMail mail.Sender) *Server {
	return &Server{db: db, verifyGoogle: verifyGoogle, sendMail: sendMail}
}

// Handler returns the router with every endpoint mounted.
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})
	mux.HandleFunc("POST /auth/register", s.register)
	mux.HandleFunc("POST /auth/login", s.login)
	mux.HandleFunc("POST /auth/google", s.google)
	mux.HandleFunc("POST /auth/logout", s.logout)
	mux.HandleFunc("POST /auth/password/forgot", s.forgotPassword)
	mux.HandleFunc("POST /auth/password/reset", s.resetPassword)
	mux.HandleFunc("GET /me", s.me)
	mux.HandleFunc("DELETE /me", s.deleteMe)
	mux.HandleFunc("POST /sync/{table}", s.syncPush)
	mux.HandleFunc("GET /sync/{table}", s.syncPull)
	return mux
}
