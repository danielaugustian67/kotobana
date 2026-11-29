package httpapi

import (
	"crypto/subtle"
	"database/sql"
	"errors"
	"fmt"
	"log"
	"net/http"
	"strings"

	"kotobana/backend/internal/auth"
)

const (
	resetSubject = "Kode reset password Kotobana"
	resetBody    = "Kode reset password kamu: %s\n\nBerlaku 15 menit. Abaikan email ini kalau kamu tidak memintanya."
	maxAttempts  = 5 // failed guesses per account per 24 hours
	maxSends     = 5 // codes per account per 24 hours
)

// forgotPassword emails a reset code. It answers 204 whether or not the email has an account,
// and sends in the background so the response time does not tell either.
func (s *Server) forgotPassword(w http.ResponseWriter, r *http.Request) {
	var in struct{ Email string }
	if readJSON(w, r, &in) != nil {
		fail(w, http.StatusBadRequest, "bad_request")
		return
	}
	email := strings.ToLower(strings.TrimSpace(in.Email))
	code := auth.NewCode()
	// Per account and 24-hour window: a new code at most once a minute and maxSends times, and none
	// once maxAttempts guesses failed. A new code keeps the window's failed guesses.
	err := s.db.QueryRow(`
		INSERT INTO password_resets AS p (user_id, code_hash, expires_at)
		SELECT id, $2, now() + interval '15 minutes' FROM users WHERE email = $1
		ON CONFLICT (user_id) DO UPDATE SET
		  code_hash = excluded.code_hash, created_at = now(), expires_at = excluded.expires_at,
		  attempts     = CASE WHEN p.window_start < now() - interval '24 hours' THEN 0 ELSE p.attempts END,
		  sends        = CASE WHEN p.window_start < now() - interval '24 hours' THEN 1 ELSE p.sends + 1 END,
		  window_start = CASE WHEN p.window_start < now() - interval '24 hours' THEN now() ELSE p.window_start END
		WHERE p.window_start < now() - interval '24 hours'
		   OR (p.created_at < now() - interval '60 seconds' AND p.sends < $3 AND p.attempts < $4)
		RETURNING user_id`, email, auth.HashToken(code), maxSends, maxAttempts).Scan(new(string))
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		internal(w, err)
		return
	}
	if err == nil {
		go func() {
			if err := s.sendMail(email, resetSubject, fmt.Sprintf(resetBody, code)); err != nil {
				log.Printf("reset mail to %s failed: %v", email, err)
			}
		}()
	}
	w.WriteHeader(http.StatusNoContent)
}

// resetPassword sets a new password with an emailed code, signs out every device and signs in here.
func (s *Server) resetPassword(w http.ResponseWriter, r *http.Request) {
	var in struct{ Email, Code, Password string }
	if readJSON(w, r, &in) != nil {
		fail(w, http.StatusBadRequest, "bad_request")
		return
	}
	if len(in.Password) < 8 || len(in.Password) > 128 {
		fail(w, http.StatusBadRequest, "weak_password")
		return
	}
	email := strings.ToLower(strings.TrimSpace(in.Email))

	tx, err := s.db.Begin()
	if err != nil {
		internal(w, err)
		return
	}
	defer tx.Rollback()
	var id, hash string
	var usable bool
	err = tx.QueryRow(`
		SELECT r.user_id::text, r.code_hash, r.expires_at > now() AND r.attempts < $2
		FROM password_resets r JOIN users u ON u.id = r.user_id
		WHERE u.email = $1 FOR UPDATE OF r`, email, maxAttempts).Scan(&id, &hash, &usable)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && !usable) {
		fail(w, http.StatusBadRequest, "invalid_code")
		return
	}
	if err != nil {
		internal(w, err)
		return
	}
	if subtle.ConstantTimeCompare([]byte(hash), []byte(auth.HashToken(in.Code))) != 1 {
		if _, err := tx.Exec(`UPDATE password_resets SET attempts = attempts + 1 WHERE user_id = $1`, id); err != nil {
			internal(w, err)
			return
		}
		if err := tx.Commit(); err != nil {
			internal(w, err)
			return
		}
		fail(w, http.StatusBadRequest, "invalid_code")
		return
	}
	_, err = tx.Exec(`UPDATE users SET password_hash = $2 WHERE id = $1`, id, auth.HashPassword(in.Password))
	if err == nil {
		_, err = tx.Exec(`DELETE FROM sessions WHERE user_id = $1`, id)
	}
	if err == nil {
		_, err = tx.Exec(`DELETE FROM password_resets WHERE user_id = $1`, id)
	}
	if err == nil {
		err = tx.Commit()
	}
	if err != nil {
		internal(w, err)
		return
	}
	s.issue(w, http.StatusOK, user{id, email})
}
