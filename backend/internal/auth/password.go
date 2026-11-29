// Package auth holds the credential primitives: password hashing, session tokens and Google ID tokens.
package auth

import (
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"fmt"
	"strconv"
	"strings"
)

const pbkdf2Iter = 600_000 // OWASP 2023 minimum for PBKDF2-SHA256

// HashPassword returns "pbkdf2-sha256$<iter>$<salt hex>$<key hex>".
func HashPassword(pw string) string {
	salt := make([]byte, 16)
	rand.Read(salt)
	key, err := pbkdf2.Key(sha256.New, pw, salt, pbkdf2Iter, 32)
	if err != nil {
		panic(err) // only for invalid parameters, which are constants here
	}
	return fmt.Sprintf("pbkdf2-sha256$%d$%x$%x", pbkdf2Iter, salt, key)
}

// CheckPassword reports whether pw matches a hash made by HashPassword.
func CheckPassword(stored, pw string) bool {
	p := strings.Split(stored, "$")
	if len(p) != 4 {
		return false
	}
	iter, err1 := strconv.Atoi(p[1])
	salt, err2 := hex.DecodeString(p[2])
	want, err3 := hex.DecodeString(p[3])
	if err1 != nil || err2 != nil || err3 != nil {
		return false
	}
	got, err := pbkdf2.Key(sha256.New, pw, salt, iter, len(want))
	return err == nil && subtle.ConstantTimeCompare(got, want) == 1
}
