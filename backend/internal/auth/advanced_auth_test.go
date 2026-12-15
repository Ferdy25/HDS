package auth

import (
	"bytes"
	"crypto/rand"
	"crypto/rsa"
	"github.com/golang-jwt/jwt/v5"
	"testing"
	"time"
)

func TestEmailCodeScope(t *testing.T) {
	key := bytes.Repeat([]byte{1}, 32)
	for i := 0; i < 20; i++ {
		code, err := newCode()
		if err != nil || !validCode(code) {
			t.Fatal("bad code")
		}
	}
	if validCode("12345x") || validCode("12345") {
		t.Fatal("invalid code accepted")
	}
	h := codeDigest(key, "register", "a@example.com", "012345")
	if h == codeDigest(key, "reset", "a@example.com", "012345") || h == codeDigest(key, "register", "b@example.com", "012345") {
		t.Fatal("scope mismatch")
	}
}
func TestGoogleRegistrationPolicy(t *testing.T) {
	for _, tc := range []struct {
		email, hd string
		verified bool
		want string
	}{
		{"new@gmail.com", "", true, ""},
		{"new@example.com", "example.com", true, ""},
		{"new@example.com", "", true, "google_email_verification_required"},
		{"new@gmail.com", "", false, "google_email_verification_required"},
		{"a..b@gmail.com", "", true, "google_email_unsupported"},
	} {
		g := &googleClaims{Email: tc.email, HD: tc.hd, EmailVerified: tc.verified}
		if got := googleRegistrationFailure(g); got != tc.want {
			t.Errorf("registration policy: got %q, want %q", got, tc.want)
		}
	}
}

func TestGoogleExplicitLinkEmailMatch(t *testing.T) {
	g := &googleClaims{Email: "example@gmail.com", EmailVerified: true}
	for _, email := range []string{"example@gmail.com", "ex.ample@gmail.com", "example+tag@googlemail.com"} {
		if !googleMatchesAccountEmail(g, email) {
			t.Errorf("same mailbox rejected: %q", email)
		}
	}
	if googleMatchesAccountEmail(g, "other@gmail.com") || googleMatchesAccountEmail(g, "example@example.com") {
		t.Fatal("different mailbox accepted")
	}
	g = &googleClaims{Email: "example@other.com", EmailVerified: true}
	if googleEmailAuthoritative(g) || googleMatchesAccountEmail(g, "ex.ample@other.com") {
		t.Fatal("third-party email treated as authoritative or aliased")
	}
}

func TestGoogleClaims(t *testing.T) {
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	c := googleClaims{Email: "a@gmail.com", EmailVerified: true, RegisteredClaims: jwt.RegisteredClaims{Subject: "google-user", Issuer: "https://accounts.google.com", Audience: jwt.ClaimStrings{"client"}, IssuedAt: jwt.NewNumericDate(time.Now()), ExpiresAt: jwt.NewNumericDate(time.Now().Add(time.Minute))}}
	sign := func() string {
		raw, e := jwt.NewWithClaims(jwt.SigningMethodRS256, c).SignedString(key)
		if e != nil {
			t.Fatal(e)
		}
		return raw
	}
	kf := func(*jwt.Token) (any, error) { return &key.PublicKey, nil }
	raw := sign()
	if _, err = parseGoogle(raw, "client", kf); err != nil {
		t.Fatal(err)
	}
	if _, err = parseGoogle(raw, "wrong", kf); err == nil {
		t.Fatal("wrong audience accepted")
	}
	c.EmailVerified = false
	if _, err = parseGoogle(sign(), "client", kf); err == nil {
		t.Fatal("unverified email accepted")
	}
	c.EmailVerified = true
	c.Issuer = "https://example.com"
	if _, err = parseGoogle(sign(), "client", kf); err == nil {
		t.Fatal("wrong issuer accepted")
	}
}
