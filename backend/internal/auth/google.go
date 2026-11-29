package auth

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"time"
)

type GoogleClaims struct{ Sub, Email string }

// GoogleVerifier checks a Google ID token and returns who it belongs to.
type GoogleVerifier func(idToken string) (GoogleClaims, error)

// NewGoogleVerifier checks ID tokens (from google_sign_in on the phone) for this app's client ID.
func NewGoogleVerifier(clientID string) GoogleVerifier {
	hc := &http.Client{Timeout: 10 * time.Second}
	return func(idToken string) (GoogleClaims, error) {
		if clientID == "" {
			return GoogleClaims{}, errors.New("GOOGLE_CLIENT_ID not set")
		}
		// ponytail: Google's tokeninfo endpoint checks the signature; verify locally against Google's JWKS if sign-in volume grows.
		resp, err := hc.Get("https://oauth2.googleapis.com/tokeninfo?id_token=" + url.QueryEscape(idToken))
		if err != nil {
			return GoogleClaims{}, err
		}
		defer resp.Body.Close()
		var t struct {
			Aud, Iss, Sub, Email string
			EmailVerified        string `json:"email_verified"`
		}
		if resp.StatusCode != http.StatusOK || json.NewDecoder(resp.Body).Decode(&t) != nil {
			return GoogleClaims{}, fmt.Errorf("tokeninfo status %d", resp.StatusCode)
		}
		if t.Aud != clientID || (t.Iss != "accounts.google.com" && t.Iss != "https://accounts.google.com") ||
			t.EmailVerified != "true" || t.Sub == "" {
			return GoogleClaims{}, errors.New("token not for this app, or email unverified")
		}
		return GoogleClaims{Sub: t.Sub, Email: t.Email}, nil
	}
}
