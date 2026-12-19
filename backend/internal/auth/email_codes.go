package auth

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"math/big"
	"net"
	"net/http"
	"net/smtp"
	"os"
	"time"
)

func newCode() (string, error) {
	n, err := rand.Int(rand.Reader, big.NewInt(1000000))
	if err != nil {
		return "", err
	}
	return fmt.Sprintf("%06d", n.Int64()), nil
}
func codeDigest(key []byte, purpose, email, code string) string {
	h := hmac.New(sha256.New, key)
	fmt.Fprintf(h, "hds-email-code-v1\x00%s\x00%s\x00%s", purpose, email, code)
	return hex.EncodeToString(h.Sum(nil))
}
func validCode(code string) bool {
	if len(code) != 6 {
		return false
	}
	for _, c := range code {
		if c < '0' || c > '9' {
			return false
		}
	}
	return true
}

type mailConfig struct{ host, port, user, password, from string }

func smtpConfig() (mailConfig, bool) {
	c := mailConfig{os.Getenv("HDS_SMTP_HOST"), os.Getenv("HDS_SMTP_PORT"), os.Getenv("HDS_SMTP_USER"), os.Getenv("HDS_SMTP_PASSWORD"), os.Getenv("HDS_SMTP_FROM")}
	if c.port == "" {
		c.port = "587"
	}
	from, ok := normalizeEmail(c.from)
	c.from = from
	return c, ok && c.host != "" && c.user != "" && c.password != "" && (c.port == "465" || c.port == "587")
}
func (c mailConfig) send(ctx context.Context, email, purpose, code string) error {
	addr := net.JoinHostPort(c.host, c.port)
	d := net.Dialer{Timeout: 5 * time.Second}
	raw, err := d.DialContext(ctx, "tcp", addr)
	if err != nil {
		return err
	}
	defer raw.Close()
	_ = raw.SetDeadline(time.Now().Add(8 * time.Second))
	tlsConfig := &tls.Config{ServerName: c.host, MinVersion: tls.VersionTLS12}
	var conn net.Conn = raw
	if c.port == "465" {
		t := tls.Client(raw, tlsConfig)
		if err = t.HandshakeContext(ctx); err != nil {
			return err
		}
		conn = t
	}
	client, err := smtp.NewClient(conn, c.host)
	if err != nil {
		return err
	}
	defer client.Close()
	if c.port == "587" {
		if ok, _ := client.Extension("STARTTLS"); !ok {
			return errors.New("SMTP TLS unavailable")
		}
		if err = client.StartTLS(tlsConfig); err != nil {
			return err
		}
	}
	if err = client.Auth(smtp.PlainAuth("", c.user, c.password, c.host)); err != nil {
		return err
	}
	if err = client.Mail(c.from); err != nil {
		return err
	}
	if err = client.Rcpt(email); err != nil {
		return err
	}
	body, err := client.Data()
	if err != nil {
		return err
	}
	_, err = fmt.Fprintf(body, "From: %s\r\nTo: %s\r\nSubject: HDS verification code\r\nMIME-Version: 1.0\r\nContent-Type: text/plain; charset=UTF-8\r\n\r\nYour HDS %s code is %s. It expires in 10 minutes. Do not share it.\r\nIf you did not request this, ignore this message.\r\n", c.from, email, purpose, code)
	closeErr := body.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return client.Quit()
}
func (s *service) requestCode(purpose string) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		var in struct {
			Email string `json:"email"`
		}
		if !decode(w, r, &in) {
			return
		}
		email, ok := normalizeEmail(in.Email)
		if purpose == "register" {
			email, ok = registrationEmail(in.Email)
		}
		if !ok {
			fail(w, 400, "invalid_email")
			return
		}
		cfg, ok := smtpConfig()
		if !ok {
			fail(w, 503, "email_not_configured")
			return
		}
		ctx := r.Context()
		var accountID string
		if purpose == "verify" {
			c, ok := s.identity(w, r)
			if !ok {
				return
			}
			accountID = c.Subject
		}
		tx, err := s.db.BeginTx(ctx, nil)
		if err != nil {
			s.internal(w, "otp_begin")
			return
		}
		defer tx.Rollback()
		if _, err = tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1,0))`, "otp:"+email); err != nil {
			s.internal(w, "otp_lock")
			return
		}
		if purpose == "verify" {
			var actual string
			err = tx.QueryRowContext(ctx, `SELECT email FROM accounts WHERE id=$1`, accountID).Scan(&actual)
			if err != nil {
				s.internal(w, "otp_account")
				return
			}
			if actual != email {
				fail(w, 400, "invalid_email")
				return
			}
		}
		if purpose == "reset" {
			err = tx.QueryRowContext(ctx, `SELECT id::text FROM accounts WHERE email=$1 AND email_verified_at IS NOT NULL`, email).Scan(&accountID)
			if errors.Is(err, sql.ErrNoRows) {
				reply(w, 202, map[string]string{"status": "accepted"})
				return
			}
			if err != nil {
				s.internal(w, "otp_account")
				return
			}
		}
		var recent bool
		err = tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM auth_email_codes WHERE email=$1 AND created_at>now()-interval '60 seconds')`, email).Scan(&recent)
		if err != nil {
			s.internal(w, "otp_cooldown")
			return
		}
		if recent {
			reply(w, 202, map[string]string{"status": "accepted"})
			return
		}
		code, err := newCode()
		if err != nil {
			s.internal(w, "otp_random")
			return
		}
		_, err = tx.ExecContext(ctx, `INSERT INTO auth_email_codes(purpose,email,account_id,code_hash,expires_at) VALUES($1,$2,NULLIF($3,'')::uuid,$4,now()+interval '10 minutes') ON CONFLICT(purpose,email) DO UPDATE SET account_id=excluded.account_id,code_hash=excluded.code_hash,created_at=now(),expires_at=excluded.expires_at,attempts=0,consumed_at=NULL`, purpose, email, accountID, codeDigest(s.key, purpose, email, code))
		if err != nil {
			s.internal(w, "otp_store")
			return
		}
		if err = tx.Commit(); err != nil {
			s.internal(w, "otp_commit")
			return
		}
		if err = cfg.send(ctx, email, purpose, code); err != nil {
			s.log.Warn("email_delivery_failed", "purpose", purpose)
			if purpose != "reset" {
				fail(w, 503, "email_delivery_failed")
				return
			}
		}
		reply(w, 202, map[string]string{"status": "accepted"})
	}
}

// Caller must commit the transaction on invalid attempts as well as on success.
func (s *service) consumeCode(ctx context.Context, tx *sql.Tx, purpose, email, accountID, code string) (bool, error) {
    return s.checkCode(ctx, tx, purpose, email, accountID, code, true)
}

func (s *service) checkCode(ctx context.Context, tx *sql.Tx, purpose, email, accountID, code string, consume bool) (bool, error) {
	if !validCode(code) {
		return false, nil
	}
	var hash, owner string
	var attempts int
	var expiry time.Time
	var consumed sql.NullTime
	err := tx.QueryRowContext(ctx, `SELECT code_hash,COALESCE(account_id::text,''),attempts,expires_at,consumed_at FROM auth_email_codes WHERE purpose=$1 AND email=$2 FOR UPDATE`, purpose, email).Scan(&hash, &owner, &attempts, &expiry, &consumed)
	if errors.Is(err, sql.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if consumed.Valid || attempts >= 5 || !time.Now().Before(expiry) || owner != accountID {
		return false, nil
	}
	ok := hmac.Equal([]byte(hash), []byte(codeDigest(s.key, purpose, email, code)))
    if ok && !consume { return true, nil }
    _, err = tx.ExecContext(ctx, `UPDATE auth_email_codes SET attempts=attempts+1,consumed_at=CASE WHEN $3 THEN now() ELSE consumed_at END WHERE purpose=$1 AND email=$2`, purpose, email, ok)
	return ok, err
}
// Preview a registration OTP without consuming it. Final registration still
// revalidates and consumes it atomically with account creation.
func (s *service) checkRegistrationCode(w http.ResponseWriter, r *http.Request) {
 var in struct { Email string `json:"email"`; Code string `json:"code"` }
 if !decode(w, r, &in) { return }
 email, ok := registrationEmail(in.Email)
 if !ok || !validCode(in.Code) { fail(w, 400, "invalid_code"); return }
 ctx := r.Context()
 tx, err := s.db.BeginTx(ctx, nil)
 if err != nil { s.internal(w, "register_preview_begin"); return }
 defer tx.Rollback()
 ok, err = s.checkCode(ctx, tx, "register", email, "", in.Code, false)
 if err != nil { s.internal(w, "register_preview_code"); return }
 if !ok {
  if tx.Commit() != nil { s.internal(w, "register_preview_commit"); return }
  fail(w, 400, "invalid_code"); return
 }
 // Do not disclose whether an email is registered before proof of ownership.
 var exists bool
 key := gmailRegistrationKey(email)
 err = tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM accounts WHERE email=$1 OR ($2<>'' AND lower(split_part(email,'@',2)) IN ('gmail.com','googlemail.com') AND replace(split_part(lower(split_part(email,'@',1)),'+',1),'.','') || '@gmail.com' = $2))`, email, key).Scan(&exists)
 if err != nil { s.internal(w, "register_preview_account"); return }
 if tx.Commit() != nil { s.internal(w, "register_preview_commit"); return }
 if exists { fail(w, 409, "registration_unavailable"); return }
 reply(w, 200, map[string]string{"status":"verified"})
}

func (s *service) verifyEmail(w http.ResponseWriter, r *http.Request) {
	c, ok := s.identity(w, r)
	if !ok {
		return
	}
	var in struct {
		Code string `json:"code"`
	}
	if !decode(w, r, &in) {
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		s.internal(w, "verify_begin")
		return
	}
	defer tx.Rollback()
	var email string
	err = tx.QueryRowContext(ctx, `SELECT email FROM accounts WHERE id=$1 FOR UPDATE`, c.Subject).Scan(&email)
	if err != nil {
		s.internal(w, "verify_account")
		return
	}
	var live bool
	err = tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM auth_sessions WHERE id=$1 AND account_id=$2 AND revoked_at IS NULL AND expires_at>now())`, c.SessionID, c.Subject).Scan(&live)
	if err != nil {
		s.internal(w, "verify_session")
		return
	}
	if !live {
		fail(w, 401, "unauthorized")
		return
	}
	ok, err = s.consumeCode(ctx, tx, "verify", email, c.Subject, in.Code)
	if err != nil {
		s.internal(w, "verify_code")
		return
	}
	if !ok {
		if tx.Commit() != nil {
			s.internal(w, "verify_commit")
			return
		}
		fail(w, 400, "invalid_code")
		return
	}
	_, err = tx.ExecContext(ctx, `UPDATE accounts SET email_verified_at=COALESCE(email_verified_at,now()) WHERE id=$1`, c.Subject)
	if err != nil || tx.Commit() != nil {
		s.internal(w, "verify_save")
		return
	}
	reply(w, 200, map[string]string{"status": "verified"})
}
func (s *service) resetPassword(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Email    string `json:"email"`
		Code     string `json:"code"`
		Password string `json:"password"`
	}
	if !decode(w, r, &in) {
		return
	}
	email, ok := normalizeEmail(in.Email)
	if !ok || !validPassword(in.Password) || !validCode(in.Code) {
		fail(w, 400, "invalid_reset")
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		s.internal(w, "reset_begin")
		return
	}
	defer tx.Rollback()
	var id string
	err = tx.QueryRowContext(ctx, `SELECT id::text FROM accounts WHERE email=$1 AND email_verified_at IS NOT NULL FOR UPDATE`, email).Scan(&id)
	if errors.Is(err, sql.ErrNoRows) {
		fail(w, 400, "invalid_code")
		return
	}
	if err != nil {
		s.internal(w, "reset_account")
		return
	}
	ok, err = s.consumeCode(ctx, tx, "reset", email, id, in.Code)
	if err != nil {
		s.internal(w, "reset_code")
		return
	}
	if !ok {
		if tx.Commit() != nil {
			s.internal(w, "reset_commit")
			return
		}
		fail(w, 400, "invalid_code")
		return
	}
	hash, err := passwordHash(in.Password)
	if err != nil {
		s.internal(w, "reset_hash")
		return
	}
	_, err = tx.ExecContext(ctx, `UPDATE accounts SET password_hash=$1,updated_at=now() WHERE id=$2`, hash, id)
	if err != nil {
		s.internal(w, "reset_password")
		return
	}
	_, err = tx.ExecContext(ctx, `UPDATE auth_sessions SET revoked_at=now() WHERE account_id=$1 AND revoked_at IS NULL`, id)
	if err != nil || tx.Commit() != nil {
		s.internal(w, "reset_sessions")
		return
	}
	reply(w, 200, map[string]string{"status": "password_reset"})
}
