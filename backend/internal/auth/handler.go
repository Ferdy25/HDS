package auth

import (
	"bytes"
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/mail"
	"os"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5/pgconn"
	"hds.local/backend/internal/syncapi"
)

type service struct {
	db         *sql.DB
	key        []byte
	log        *slog.Logger
	dummyHash  string
	slots      chan struct{}
	mu         sync.Mutex
	window     time.Time
	attempts   int
	betaLimits requestLimits
}

type account struct {
	ID          string `json:"id"`
	Email       string `json:"email"`
	DisplayName string `json:"display_name"`
	Bio         string `json:"bio"`
}

type credentials struct {
	Email       string `json:"email"`
	Password    string `json:"password"`
	DisplayName string `json:"display_name,omitempty"`
	Code        string `json:"code,omitempty"`
}

type refreshInput struct {
	RefreshToken string `json:"refresh_token"`
}

type tokenResponse struct {
	AccessToken  string  `json:"access_token"`
	RefreshToken string  `json:"refresh_token"`
	TokenType    string  `json:"token_type"`
	Account      account `json:"account"`
}

// Mount returns the V8 API plus the V9 authentication endpoints.
func Mount(base http.Handler, db *sql.DB, encodedKey string, logger *slog.Logger) (http.Handler, error) {
	key, err := hex.DecodeString(encodedKey)
	if err != nil || len(key) != 32 {
		return nil, errors.New("HDS_AUTH_SIGNING_KEY must contain 64 hex characters")
	}
	dummy, err := passwordHash("unused-dummy-password")
	if err != nil {
		return nil, err
	}
	s := &service{db: db, key: key, log: logger, dummyHash: dummy, slots: make(chan struct{}, 2)}
	mux := http.NewServeMux()
	mux.Handle("/", base)
	mux.HandleFunc("POST /api/v1/auth/register", s.limited(s.register))
	mux.HandleFunc("POST /api/v1/auth/register/check", s.limited(s.checkRegistrationCode))
	mux.HandleFunc("POST /api/v1/auth/register/account", s.limited(s.register))
	mux.HandleFunc("POST /api/v1/auth/register/code", s.limited(s.requestCode("register")))
	mux.HandleFunc("POST /api/v1/auth/email/code", s.limited(s.requestCode("verify")))
	mux.HandleFunc("POST /api/v1/auth/email/verify", s.limited(s.verifyEmail))
	mux.HandleFunc("POST /api/v1/auth/password/code", s.limited(s.requestCode("reset")))
	mux.HandleFunc("POST /api/v1/auth/password/reset", s.limited(s.resetPassword))
	mux.HandleFunc("POST /api/v1/auth/google", s.limited(s.googleLogin))
	mux.HandleFunc("POST /api/v1/auth/google/link", s.limited(s.googleLink))
	mux.HandleFunc("POST /api/v1/auth/login", s.limited(s.login))
	mux.HandleFunc("POST /api/v1/auth/refresh", s.refresh)
	mux.HandleFunc("POST /api/v1/auth/logout", s.logout)
	mux.HandleFunc("GET /api/v1/auth/me", s.me)
	mux.HandleFunc("PATCH /api/v1/auth/me", s.updateProfile)
	syncapi.Mount(mux, db, func(w http.ResponseWriter, r *http.Request) (string, bool) {
		c, ok := s.identity(w, r)
		if !ok {
			return "", false
		}
		return c.Subject, true
	}, logger)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if os.Getenv("HDS_PUBLIC_BETA") == "true" {
			w.Header().Set("Cache-Control", "no-store")
			w.Header().Set("X-Content-Type-Options", "nosniff")
			if !s.betaLimits.allow("api-ip:"+clientIP(r), 1200, time.Minute) {
				rateReject(w)
				return
			}
			if r.ContentLength > 12<<20 {
				fail(w, 413, "payload_too_large")
				return
			}
			r.Body = http.MaxBytesReader(w, r.Body, 12<<20)
		}
		if strings.HasPrefix(r.URL.Path, "/api/v1/auth/") {
			w.Header().Set("Cache-Control", "no-store")
			w.Header().Set("X-Content-Type-Options", "nosniff")
		}
		mux.ServeHTTP(w, r)
	}), nil
}

// Local-dev global limit; protects the memory-intensive password hashing path.
// Production requires per-client/account limits at a trusted ingress.
func (s *service) limited(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if os.Getenv("HDS_PUBLIC_BETA") == "true" {
			ip := clientIP(r)
			if !s.betaLimits.allow("auth-ip:"+ip, 30, time.Minute) {
				rateReject(w)
				return
			}
			r.Body = http.MaxBytesReader(w, r.Body, 8192)
			body, err := io.ReadAll(r.Body)
			r.Body.Close()
			if err != nil {
				fail(w, 400, "invalid_json")
				return
			}
			r.Body = io.NopCloser(bytes.NewReader(body))
			var target struct {
				Email string `json:"email"`
			}
			if json.Unmarshal(body, &target) == nil && target.Email != "" {
				key := sha256.Sum256([]byte(strings.ToLower(strings.TrimSpace(target.Email))))
				if !s.betaLimits.allow("email:"+hex.EncodeToString(key[:]), 12, time.Minute) {
					rateReject(w)
					return
				}
			}
		}
		s.mu.Lock()
		if time.Since(s.window) >= time.Minute {
			s.window = time.Now()
			s.attempts = 0
		}
		s.attempts++
		allowed := s.attempts <= 30 || (os.Getenv("HDS_PUBLIC_BETA") == "true" && s.attempts <= 120)
		s.mu.Unlock()
		if !allowed {
			w.Header().Set("Retry-After", "60")
			fail(w, 429, "rate_limited")
			return
		}
		select {
		case s.slots <- struct{}{}:
			defer func() { <-s.slots }()
			next(w, r)
		default:
			w.Header().Set("Retry-After", "2")
			fail(w, 429, "busy")
		}
	}
}

func reply(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func fail(w http.ResponseWriter, status int, code string) {
	reply(w, status, map[string]string{"error": code})
}

func (s *service) internal(w http.ResponseWriter, operation string) {
	// Never log passwords, tokens, email addresses or raw database errors.
	s.log.Error("auth_operation_failed", "operation", operation)
	fail(w, 500, "internal_error")
}

func decode(w http.ResponseWriter, r *http.Request, v any) bool {
	r.Body = http.MaxBytesReader(w, r.Body, 8192)
	d := json.NewDecoder(r.Body)
	d.DisallowUnknownFields()
	if err := d.Decode(v); err != nil || d.Decode(new(any)) != io.EOF {
		fail(w, 400, "invalid_json")
		return false
	}
	return true
}

func normalizeEmail(raw string) (string, bool) {
	email := strings.ToLower(strings.TrimSpace(raw))
	if len(email) < 3 || len(email) > 254 {
		return "", false
	}
	for _, c := range email {
		if c <= 32 || c >= 127 {
			return "", false
		}
	}
	a, err := mail.ParseAddress(email)
	return email, err == nil && a.Address == email && a.Name == "" && strings.Count(email, "@") == 1
}

func validPassword(password string) bool {
	return utf8.ValidString(password) && len(password) >= 12 && len(password) <= 128
}

func scanAccount(row interface{ Scan(...any) error }) (account, error) {
	var a account
	err := row.Scan(&a.ID, &a.Email, &a.DisplayName, &a.Bio)
	return a, err
}

func (s *service) issue(ctx context.Context, tx *sql.Tx, a account) (tokenResponse, error) {
	var sid string
	var expiry time.Time
	err := tx.QueryRowContext(ctx, `INSERT INTO auth_sessions(account_id,expires_at)
        VALUES($1,$2) RETURNING id::text,expires_at`, a.ID, time.Now().UTC().Add(sessionTTL)).Scan(&sid, &expiry)
	if err != nil {
		return tokenResponse{}, err
	}
	return s.issueForSession(ctx, tx, a, sid, expiry)
}

func (s *service) issueForSession(ctx context.Context, tx *sql.Tx, a account, sid string, expiry time.Time) (tokenResponse, error) {
	refresh, err := newRefresh()
	if err != nil {
		return tokenResponse{}, err
	}
	access, err := signAccess(s.key, a.ID, sid, expiry)
	if err != nil {
		return tokenResponse{}, err
	}
	_, err = tx.ExecContext(ctx, `INSERT INTO auth_refresh_tokens(token_hash,session_id) VALUES($1,$2)`, digest(refresh), sid)
	if err != nil {
		return tokenResponse{}, err
	}
	return tokenResponse{AccessToken: access, RefreshToken: refresh, TokenType: "Bearer", Account: a}, nil
}

func (s *service) register(w http.ResponseWriter, r *http.Request) {
	var in credentials
	if !decode(w, r, &in) {
		return
	}
	email, ok := registrationEmail(in.Email)
	name := strings.TrimSpace(in.DisplayName)
	if !ok || !validPassword(in.Password) || !validCode(in.Code) || utf8.RuneCountInString(name) > 60 {
		fail(w, 400, "invalid_registration")
		return
	}
	if name == "" {
		name = "HDS User"
	}
	hash, err := passwordHash(in.Password)
	if err != nil {
		s.internal(w, "hash")
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		s.internal(w, "register_begin")
		return
	}
	defer tx.Rollback()
	// Serialize registrations targeting the same Gmail mailbox. This checks
	// legacy aliases too; it does not merge accounts or authenticate by email.
	if key := gmailRegistrationKey(email); key != "" {
		if _, err := tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1,0))`, key); err != nil {
			s.internal(w, "register_gmail_lock")
			return
		}
		var exists bool
		err := tx.QueryRowContext(ctx, `SELECT EXISTS (
            SELECT 1 FROM accounts
            WHERE lower(split_part(email,'@',2)) IN ('gmail.com','googlemail.com')
            AND replace(split_part(lower(split_part(email,'@',1)),'+',1),'.','') || '@gmail.com' = $1
        )`, key).Scan(&exists)
		if err != nil {
			s.internal(w, "register_gmail_lookup")
			return
		}
		if exists {
			fail(w, 409, "registration_unavailable")
			return
		}
	}
	verified, err := s.consumeCode(ctx, tx, "register", email, "", in.Code)
	if err != nil {
		s.internal(w, "register_code")
		return
	}
	if !verified {
		if tx.Commit() != nil {
			s.internal(w, "register_code_commit")
			return
		}
		fail(w, 400, "invalid_code")
		return
	}
	a, err := scanAccount(tx.QueryRowContext(ctx, `INSERT INTO accounts(id,email,password_hash,display_name,email_verified_at)
        VALUES(gen_random_uuid(),$1,$2,$3,now()) RETURNING id::text,email,display_name,bio`, email, hash, name))
	if err != nil {
		var pe *pgconn.PgError
		if errors.As(err, &pe) && pe.Code == "23505" {
			fail(w, 409, "registration_unavailable")
			return
		}
		s.internal(w, "register_insert")
		return
	}
	if r.URL.Path == "/api/v1/auth/register/account" {
		if err = tx.Commit(); err != nil {
			s.internal(w, "register_commit")
			return
		}
		reply(w, 201, map[string]string{"status": "registered"})
		return
	}
	response, err := s.issue(ctx, tx, a)
	if err != nil {
		s.internal(w, "register_session")
		return
	}
	if tx.Commit() != nil {
		s.internal(w, "register_commit")
		return
	}
	reply(w, 201, response)
}

func (s *service) login(w http.ResponseWriter, r *http.Request) {
	var in credentials
	if !decode(w, r, &in) {
		return
	}
	email, ok := normalizeEmail(in.Email)
	if !ok || !validPassword(in.Password) {
		fail(w, 401, "invalid_credentials")
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		s.internal(w, "login_begin")
		return
	}
	defer tx.Rollback()
	var a account
	var hash string
	err = tx.QueryRowContext(ctx, `SELECT id::text,email,display_name,bio,password_hash
        FROM accounts WHERE email=$1 FOR UPDATE`, email).Scan(&a.ID, &a.Email, &a.DisplayName, &a.Bio, &hash)
	if errors.Is(err, sql.ErrNoRows) {
		_ = passwordMatches(in.Password, s.dummyHash)
		fail(w, 401, "invalid_credentials")
		return
	}
	if err != nil {
		s.internal(w, "login_read")
		return
	}
	if !passwordMatches(in.Password, hash) {
		fail(w, 401, "invalid_credentials")
		return
	}
	response, err := s.issue(ctx, tx, a)
	if err != nil {
		s.internal(w, "login_session")
		return
	}
	if tx.Commit() != nil {
		s.internal(w, "login_commit")
		return
	}
	reply(w, 200, response)
}

func (s *service) refresh(w http.ResponseWriter, r *http.Request) {
	var in refreshInput
	if !decode(w, r, &in) {
		return
	}
	if !validRefresh(in.RefreshToken) {
		fail(w, 401, "invalid_refresh")
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		s.internal(w, "refresh_begin")
		return
	}
	defer tx.Rollback()
	var sid string
	var a account
	var expiry time.Time
	var revoked, used sql.NullTime
	// Serialize all refresh operations for a session, including reuse.
	err = tx.QueryRowContext(ctx, `SELECT s.id::text,s.expires_at,s.revoked_at
        FROM auth_sessions s JOIN auth_refresh_tokens t ON t.session_id=s.id
        WHERE t.token_hash=$1 FOR UPDATE OF s`, digest(in.RefreshToken)).Scan(&sid, &expiry, &revoked)
	if errors.Is(err, sql.ErrNoRows) {
		fail(w, 401, "invalid_refresh")
		return
	}
	if err != nil {
		s.internal(w, "refresh_read")
		return
	}
	if revoked.Valid || !time.Now().Before(expiry) {
		fail(w, 401, "invalid_refresh")
		return
	}
	err = tx.QueryRowContext(ctx, `SELECT used_at FROM auth_refresh_tokens WHERE token_hash=$1`, digest(in.RefreshToken)).Scan(&used)
	if err != nil {
		s.internal(w, "refresh_token_read")
		return
	}
	if used.Valid {
		if _, err = tx.ExecContext(ctx, `UPDATE auth_sessions SET revoked_at=now() WHERE id=$1`, sid); err != nil {
			s.internal(w, "refresh_revoke")
			return
		}
		if tx.Commit() != nil {
			s.internal(w, "refresh_revoke_commit")
			return
		}
		fail(w, 401, "refresh_reuse")
		return
	}
	a, err = scanAccount(tx.QueryRowContext(ctx, `SELECT a.id::text,a.email,a.display_name,a.bio
        FROM accounts a JOIN auth_sessions s ON s.account_id=a.id WHERE s.id=$1`, sid))
	if err != nil {
		s.internal(w, "refresh_account")
		return
	}
	if _, err = tx.ExecContext(ctx, `UPDATE auth_refresh_tokens SET used_at=now() WHERE token_hash=$1`, digest(in.RefreshToken)); err != nil {
		s.internal(w, "refresh_mark")
		return
	}
	response, err := s.issueForSession(ctx, tx, a, sid, expiry)
	if err != nil {
		s.internal(w, "refresh_issue")
		return
	}
	if tx.Commit() != nil {
		s.internal(w, "refresh_commit")
		return
	}
	reply(w, 200, response)
}

// Logout accepts the refresh token so an expired access token does not prevent revocation.
func (s *service) logout(w http.ResponseWriter, r *http.Request) {
	var in refreshInput
	if !decode(w, r, &in) {
		return
	}
	if !validRefresh(in.RefreshToken) {
		fail(w, 401, "invalid_refresh")
		return
	}
	_, err := s.db.ExecContext(r.Context(), `UPDATE auth_sessions SET revoked_at=now()
        WHERE revoked_at IS NULL AND id=(SELECT session_id FROM auth_refresh_tokens WHERE token_hash=$1)`, digest(in.RefreshToken))
	if err != nil {
		s.internal(w, "logout")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *service) identity(w http.ResponseWriter, r *http.Request) (*claims, bool) {
	raw, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	if !ok || len(raw) > 4096 {
		fail(w, 401, "unauthorized")
		return nil, false
	}
	c, err := parseAccess(s.key, raw)
	if err != nil {
		fail(w, 401, "unauthorized")
		return nil, false
	}
	var exists bool
	err = s.db.QueryRowContext(r.Context(), `SELECT EXISTS(SELECT 1 FROM auth_sessions
        WHERE id=$1 AND account_id=$2 AND revoked_at IS NULL AND expires_at>now())`, c.SessionID, c.Subject).Scan(&exists)
	if err != nil {
		s.internal(w, "identity")
		return nil, false
	}
	if !exists {
		fail(w, 401, "unauthorized")
		return nil, false
	}
	if os.Getenv("HDS_PUBLIC_BETA") == "true" && !s.betaLimits.allow("account:"+c.Subject, 900, time.Minute) {
		rateReject(w)
		return nil, false
	}
	return c, true
}

func (s *service) me(w http.ResponseWriter, r *http.Request) {
	c, ok := s.identity(w, r)
	if !ok {
		return
	}
	a, err := scanAccount(s.db.QueryRowContext(r.Context(), `SELECT id::text,email,display_name,bio FROM accounts WHERE id=$1`, c.Subject))
	if err != nil {
		s.internal(w, "me")
		return
	}
	reply(w, 200, a)
}

func (s *service) updateProfile(w http.ResponseWriter, r *http.Request) {
	c, ok := s.identity(w, r)
	if !ok {
		return
	}
	var in struct {
		DisplayName string `json:"display_name"`
		Bio         string `json:"bio"`
	}
	if !decode(w, r, &in) {
		return
	}
	name, bio := strings.TrimSpace(in.DisplayName), strings.TrimSpace(in.Bio)
	if name == "" || utf8.RuneCountInString(name) > 60 || utf8.RuneCountInString(bio) > 160 {
		fail(w, 400, "invalid_profile")
		return
	}
	a, err := scanAccount(s.db.QueryRowContext(r.Context(), `UPDATE accounts SET display_name=$1,bio=$2,updated_at=now()
        WHERE id=$3 RETURNING id::text,email,display_name,bio`, name, bio, c.Subject))
	if err != nil {
		s.internal(w, "profile_update")
		return
	}
	reply(w, 200, a)
}

// Only enable public beta behind the loopback-only Docker port and Cloudflare tunnel.
func clientIP(r *http.Request) string {
	if ip := net.ParseIP(strings.TrimSpace(r.Header.Get("CF-Connecting-IP"))); ip != nil {
		return ip.String()
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err == nil {
		return host
	}
	return r.RemoteAddr
}
func rateReject(w http.ResponseWriter) {
	w.Header().Set("Retry-After", "60")
	fail(w, 429, "rate_limited")
}

type limitEntry struct {
	until time.Time
	count int
}
type requestLimits struct {
	mu      sync.Mutex
	entries map[string]limitEntry
}

func (l *requestLimits) allow(key string, max int, duration time.Duration) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := time.Now()
	if l.entries == nil {
		l.entries = make(map[string]limitEntry)
	}
	e, exists := l.entries[key]
	if !exists && len(l.entries) >= 20000 {
		for k, v := range l.entries {
			if !now.Before(v.until) {
				delete(l.entries, k)
			}
		}
		if len(l.entries) >= 20000 {
			return false
		}
	}
	if !now.Before(e.until) {
		e = limitEntry{until: now.Add(duration)}
	}
	if e.count >= max {
		return false
	}
	e.count++
	l.entries[key] = e
	return true
}
