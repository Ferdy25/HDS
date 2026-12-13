package auth

import (
	"bytes"
	"github.com/golang-jwt/jwt/v5"
	"strings"
	"testing"
	"time"
)

func TestPassword(t *testing.T) {
	a, err := passwordHash("example-password-123")
	if err != nil {
		t.Fatal(err)
	}
	b, err := passwordHash("example-password-123")
	if err != nil {
		t.Fatal(err)
	}
	if a == b || !passwordMatches("example-password-123", a) || passwordMatches("wrong-password", a) ||
		passwordMatches("example-password-123", strings.Replace(a, "m=65536", "m=999999", 1)) {
		t.Fatal("password hashing invariant failed")
	}
}

func TestToken(t *testing.T) {
	key := bytes.Repeat([]byte{1}, 32)
	signed, err := signAccess(key, "account", "session", time.Now().Add(time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	c, err := parseAccess(key, signed)
	if err != nil || c.Subject != "account" || c.SessionID != "session" {
		t.Fatal("invalid round trip", err)
	}
	if _, err = parseAccess(bytes.Repeat([]byte{2}, 32), signed); err == nil {
		t.Fatal("wrong key accepted")
	}
	expired, err := signAccess(key, "account", "session", time.Now().Add(-time.Minute))
	if err != nil {
		t.Fatal(err)
	}
	if _, err = parseAccess(key, expired); err == nil {
		t.Fatal("expired token accepted")
	}
	wrong := jwt.NewWithClaims(jwt.SigningMethodHS384, jwt.MapClaims{"sub": "account", "sid": "session", "exp": time.Now().Add(time.Hour).Unix(), "iss": issuer, "aud": audience})
	raw, err := wrong.SignedString(key)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = parseAccess(key, raw); err == nil {
		t.Fatal("wrong algorithm accepted")
	}
}

func TestInput(t *testing.T) {
	e, ok := normalizeEmail("  USER@example.com  ")
	if !ok || e != "user@example.com" {
		t.Fatal("email normalization")
	}
	if _, ok = normalizeEmail("User <user@example.com>"); ok {
		t.Fatal("display address accepted")
	}
	if validPassword("short") || validPassword(strings.Repeat("a", 129)) {
		t.Fatal("bad password accepted")
	}
	r, err := newRefresh()
	if err != nil || !validRefresh(r) || r == digest(r) {
		t.Fatal("refresh generation")
	}
}
