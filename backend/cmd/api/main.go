// Command api runs the Kotobana auth backend: email/password and Google sign-in, stored in PostgreSQL.
package main

import (
	"log"
	"net/http"
	"time"

	"kotobana/backend/internal/auth"
	"kotobana/backend/internal/config"
	"kotobana/backend/internal/database"
	"kotobana/backend/internal/httpapi"
	"kotobana/backend/internal/mail"
)

func main() {
	cfg, err := config.Load()
	if err != nil {
		log.Fatal(err)
	}
	db, err := database.Open(cfg.DatabaseURL)
	if err != nil {
		log.Fatal(err)
	}
	go func() {
		for {
			if err := database.Purge(db); err != nil {
				log.Printf("purge: %v", err)
			}
			time.Sleep(24 * time.Hour)
		}
	}()
	if cfg.SMTPUser == "" {
		log.Print("SMTP_USER not set: password-reset codes are logged, not emailed")
	}
	sendMail := mail.NewSMTP(cfg.SMTPHost, cfg.SMTPPort, cfg.SMTPUser, cfg.SMTPPass, cfg.MailFrom)
	api := httpapi.New(db, auth.NewGoogleVerifier(cfg.GoogleClientID), sendMail)
	srv := &http.Server{
		Addr:              ":" + cfg.Port,
		Handler:           api.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
	}
	log.Printf("listening on %s", srv.Addr)
	log.Fatal(srv.ListenAndServe())
}
