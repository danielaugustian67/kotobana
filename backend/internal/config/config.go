// Package config reads the backend's settings from environment variables.
package config

import (
	"errors"
	"os"
)

type Config struct {
	DatabaseURL    string // DATABASE_URL, required
	GoogleClientID string // GOOGLE_CLIENT_ID, required for POST /auth/google
	Port           string // PORT, default 8080

	// Password-reset emails. Without SMTP_USER the codes are only logged (development).
	SMTPHost string // SMTP_HOST, default smtp-relay.brevo.com
	SMTPPort string // SMTP_PORT, default 587
	SMTPUser string // SMTP_USER
	SMTPPass string // SMTP_PASS
	MailFrom string // MAIL_FROM, e.g. "Kotobana <noreply@studiodesign.live>"
}

func Load() (Config, error) {
	c := Config{
		DatabaseURL:    os.Getenv("DATABASE_URL"),
		GoogleClientID: os.Getenv("GOOGLE_CLIENT_ID"),
		Port:           env("PORT", "8080"),
		SMTPHost:       env("SMTP_HOST", "smtp-relay.brevo.com"),
		SMTPPort:       env("SMTP_PORT", "587"),
		SMTPUser:       os.Getenv("SMTP_USER"),
		SMTPPass:       os.Getenv("SMTP_PASS"),
		MailFrom:       os.Getenv("MAIL_FROM"),
	}
	if c.DatabaseURL == "" {
		return c, errors.New("DATABASE_URL not set, e.g. postgres://user:pass@host:5432/kotobana")
	}
	if c.SMTPUser != "" && c.MailFrom == "" {
		return c, errors.New("MAIL_FROM not set, e.g. Kotobana <noreply@studiodesign.live>")
	}
	return c, nil
}

func env(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}
