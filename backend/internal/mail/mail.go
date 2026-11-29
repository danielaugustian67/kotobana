// Package mail sends the backend's emails (password-reset codes) over SMTP, e.g. Brevo.
package mail

import (
	"fmt"
	"log"
	"mime"
	netmail "net/mail"
	"net/smtp"
)

// Sender delivers one plain-text email.
type Sender func(to, subject, body string) error

// NewSMTP returns a Sender for an SMTP server with STARTTLS (Brevo: smtp-relay.brevo.com:587).
// from may carry a name ("Kotobana <noreply@example.com>"). Without a user it only logs the mail,
// for local development.
func NewSMTP(host, port, user, pass, from string) Sender {
	if user == "" {
		return func(to, subject, body string) error {
			log.Printf("SMTP not configured, mail to %s not sent: %s\n%s", to, subject, body)
			return nil
		}
	}
	auth := smtp.PlainAuth("", user, pass, host)
	return func(to, subject, body string) error {
		sender, err := netmail.ParseAddress(from)
		if err != nil {
			return fmt.Errorf("MAIL_FROM %q: %w", from, err)
		}
		msg := fmt.Sprintf("From: %s\r\nTo: %s\r\nSubject: %s\r\nMIME-Version: 1.0\r\nContent-Type: text/plain; charset=UTF-8\r\n\r\n%s",
			from, to, mime.QEncoding.Encode("utf-8", subject), body)
		return smtp.SendMail(host+":"+port, auth, sender.Address, []string{to}, []byte(msg))
	}
}
