package auth

import (
	"context"
	"crypto/rsa"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"math/big"
	"net/http"
	"os"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/golang-jwt/jwt/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

type googleClaims struct {
	Email         string `json:"email"`
	EmailVerified bool   `json:"email_verified"`
	Name          string `json:"name"`
	HD            string `json:"hd"`
	jwt.RegisteredClaims
}
type googleJWK struct {
	Kid string `json:"kid"`
	Kty string `json:"kty"`
	Alg string `json:"alg"`
	N   string `json:"n"`
	E   string `json:"e"`
}

func googlePublicKey(k googleJWK) (*rsa.PublicKey, error) {
	if k.Kty != "RSA" || k.Alg != "RS256" {
		return nil, errors.New("invalid key")
	}
	n, e := base64.RawURLEncoding.DecodeString(k.N)
	if e != nil {
		return nil, e
	}
	b, e := base64.RawURLEncoding.DecodeString(k.E)
	if e != nil || len(b) > 4 {
		return nil, errors.New("invalid exponent")
	}
	ex := new(big.Int).SetBytes(b).Int64()
	mod := new(big.Int).SetBytes(n)
	if mod.BitLen() < 2048 || ex < 3 || ex > 2147483647 || ex%2 == 0 {
		return nil, errors.New("invalid RSA key")
	}
	return &rsa.PublicKey{N: mod, E: int(ex)}, nil
}
func googleKey(ctx context.Context, kid string) (*rsa.PublicKey, error) {
	req, err := http.NewRequestWithContext(ctx, "GET", "https://www.googleapis.com/oauth2/v3/certs", nil)
	if err != nil {
		return nil, err
	}
	client := &http.Client{Timeout: 6 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	res, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return nil, errors.New("key service unavailable")
	}
	var keys struct {
		Keys []googleJWK `json:"keys"`
	}
	if err = json.NewDecoder(io.LimitReader(res.Body, 65536)).Decode(&keys); err != nil {
		return nil, err
	}
	for _, k := range keys.Keys {
		if k.Kid == kid {
			return googlePublicKey(k)
		}
	}
	return nil, errors.New("unknown key")
}
func parseGoogle(raw, aud string, keyfunc jwt.Keyfunc) (*googleClaims, error) {
	c := &googleClaims{}
	t, err := jwt.ParseWithClaims(raw, c, keyfunc, jwt.WithValidMethods([]string{"RS256"}), jwt.WithAudience(aud), jwt.WithExpirationRequired(), jwt.WithIssuedAt())
	if err != nil || !t.Valid || c.Subject == "" || len(c.Subject) > 255 || !c.EmailVerified || c.IssuedAt == nil || (c.Issuer != "accounts.google.com" && c.Issuer != "https://accounts.google.com") {
		return nil, errors.New("invalid Google identity")
	}
	email, ok := normalizeEmail(c.Email)
	if !ok {
		return nil, errors.New("invalid Google email")
	}
	c.Email = email
	return c, nil
}
func (s *service) googleIdentity(w http.ResponseWriter, r *http.Request, raw string) (*googleClaims, bool) {
	aud := strings.TrimSpace(os.Getenv("HDS_GOOGLE_CLIENT_ID"))
	if aud == "" {
		fail(w, 503, "google_not_configured")
		return nil, false
	}
	c, err := parseGoogle(raw, aud, func(t *jwt.Token) (any, error) {
		kid, ok := t.Header["kid"].(string)
		if !ok || kid == "" {
			return nil, errors.New("missing key")
		}
		return googleKey(r.Context(), kid)
	})
	if err != nil {
		fail(w, 401, "invalid_google_identity")
		return nil, false
	}
	return c, true
}
// Google is authoritative for Gmail and verified Google Workspace email.
// This helper is used only after token signature and claims have been verified.
func googleEmailAuthoritative(g *googleClaims) bool {
	return g.EmailVerified && (strings.HasSuffix(g.Email, "@gmail.com") || strings.TrimSpace(g.HD) != "")
}

func googleRegistrationFailure(g *googleClaims) string {
	if _, ok := registrationEmail(g.Email); !ok {
		return "google_email_unsupported"
	}
	if !googleEmailAuthoritative(g) {
		return "google_email_verification_required"
	}
	return ""
}

// An existing account is linked only with its authenticated session and
// current password. Gmail aliases may identify the same mailbox, but never
// grant automatic login or change the stored email/account UUID.
func googleMatchesAccountEmail(g *googleClaims, email string) bool {
	if email == g.Email {
		return true
	}
	key := gmailRegistrationKey(g.Email)
	return googleEmailAuthoritative(g) && key != "" && key == gmailRegistrationKey(email)
}

func (s *service) googleLogin(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Token string `json:"id_token"`
	}
	if !decode(w, r, &in) {
		return
	}
	g, ok := s.googleIdentity(w, r, in.Token)
	if !ok {
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		s.internal(w, "google_begin")
		return
	}
	defer tx.Rollback()
	if _, err = tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1,0))`, "google:"+g.Subject); err != nil {
		s.internal(w, "google_lock")
		return
	}
	a, err := scanAccount(tx.QueryRowContext(ctx, `SELECT a.id::text,a.email,a.display_name,a.bio FROM accounts a JOIN auth_google_links l ON l.account_id=a.id WHERE l.subject=$1 FOR UPDATE OF a`, g.Subject))
	if errors.Is(err, sql.ErrNoRows) {
		// Never attach a Google identity to an existing account by email alone.
		if reason := googleRegistrationFailure(g); reason != "" {
			s.log.Info("google_signup_rejected", "reason", reason)
			fail(w, 409, reason)
			return
		}
		if key := gmailRegistrationKey(g.Email); key != "" {
			if _, err = tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1,0))`, key); err != nil {
				s.internal(w, "google_email_lock")
				return
			}
			var exists bool
			err = tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM accounts WHERE lower(split_part(email,'@',2)) IN ('gmail.com','googlemail.com') AND replace(split_part(lower(split_part(email,'@',1)),'+',1),'.','') || '@gmail.com'=$1)`, key).Scan(&exists)
			if err != nil {
				s.internal(w, "google_email_lookup")
				return
			}
			if exists {
				s.log.Info("google_signup_rejected", "reason", "existing_account")
				fail(w, 409, "link_required")
				return
			}
		}
		secret, err := newRefresh()
		if err != nil {
			s.internal(w, "google_random")
			return
		}
		hash, err := passwordHash(secret)
		if err != nil {
			s.internal(w, "google_hash")
			return
		}
		name := strings.TrimSpace(g.Name)
		if name == "" {
			name = "HDS User"
		}
		if utf8.RuneCountInString(name) > 60 {
			name = string([]rune(name)[:60])
		}
		a, err = scanAccount(tx.QueryRowContext(ctx, `INSERT INTO accounts(id,email,password_hash,display_name,email_verified_at) VALUES(gen_random_uuid(),$1,$2,$3,now()) RETURNING id::text,email,display_name,bio`, g.Email, hash, name))
		if err != nil {
			var pe *pgconn.PgError
			if errors.As(err, &pe) && pe.Code == "23505" {
				s.log.Info("google_signup_rejected", "reason", "existing_account")
				fail(w, 409, "link_required")
				return
			}
			s.internal(w, "google_create")
			return
		}
		if _, err = tx.ExecContext(ctx, `INSERT INTO auth_google_links(subject,account_id) VALUES($1,$2)`, g.Subject, a.ID); err != nil {
			s.internal(w, "google_create_link")
			return
		}
	} else if err != nil {
		s.internal(w, "google_read")
		return
	}
	response, err := s.issue(ctx, tx, a)
	if err != nil || tx.Commit() != nil {
		s.internal(w, "google_session")
		return
	}
	reply(w, 200, response)
}
func (s *service) googleLink(w http.ResponseWriter, r *http.Request) {
	c, ok := s.identity(w, r)
	if !ok {
		return
	}
	var in struct {
		Token    string `json:"id_token"`
		Password string `json:"password"`
	}
	if !decode(w, r, &in) {
		return
	}
	if !validPassword(in.Password) {
		fail(w, 401, "invalid_credentials")
		return
	}
	g, ok := s.googleIdentity(w, r, in.Token)
	if !ok {
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		s.internal(w, "link_begin")
		return
	}
	defer tx.Rollback()
	if _, err = tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1,0))`, "google:"+g.Subject); err != nil {
		s.internal(w, "link_lock")
		return
	}
	var email, hash string
	var verified sql.NullTime
	err = tx.QueryRowContext(ctx, `SELECT email,password_hash,email_verified_at FROM accounts WHERE id=$1 FOR UPDATE`, c.Subject).Scan(&email, &hash, &verified)
	if err != nil {
		s.internal(w, "link_read")
		return
	}
	if !passwordMatches(in.Password, hash) {
		fail(w, 401, "invalid_credentials")
		return
	}
	if !googleMatchesAccountEmail(g, email) {
		fail(w, 409, "google_email_mismatch")
		return
	}
	if !verified.Valid && !googleEmailAuthoritative(g) {
		fail(w, 409, "verified_matching_email_required")
		return
	}
	var live bool
	err = tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM auth_sessions WHERE id=$1 AND account_id=$2 AND revoked_at IS NULL AND expires_at>now())`, c.SessionID, c.Subject).Scan(&live)
	if err != nil {
		s.internal(w, "link_session")
		return
	}
	if !live {
		fail(w, 401, "unauthorized")
		return
	}
	_, err = tx.ExecContext(ctx, `INSERT INTO auth_google_links(subject,account_id) VALUES($1,$2) ON CONFLICT(subject) DO NOTHING`, g.Subject, c.Subject)
	if err != nil {
		var pe *pgconn.PgError
		if errors.As(err, &pe) && pe.Code == "23505" {
			fail(w, 409, "link_unavailable")
			return
		}
		s.internal(w, "link_insert")
		return
	}
	var owner string
	err = tx.QueryRowContext(ctx, `SELECT account_id::text FROM auth_google_links WHERE subject=$1`, g.Subject).Scan(&owner)
	if err != nil {
		s.internal(w, "link_owner")
		return
	}
	if owner != c.Subject {
		fail(w, 409, "link_unavailable")
		return
	}
	// A verified authoritative Google email plus the existing HDS password
	// proves ownership without an additional SMTP OTP. Do this only after
	// link ownership and the live session have been checked, in the same tx.
	if !verified.Valid {
		if _, err = tx.ExecContext(ctx, `UPDATE accounts SET email_verified_at=now() WHERE id=$1 AND email_verified_at IS NULL`, c.Subject); err != nil {
			s.internal(w, "link_verify_email")
			return
		}
	}
	if tx.Commit() != nil {
		s.internal(w, "link_commit")
		return
	}
	reply(w, 200, map[string]string{"status": "linked"})
}
