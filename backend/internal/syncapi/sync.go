// Package syncapi implements the account-scoped V10 transport foundation.
// Journal replication has a separate authenticated endpoint and storage.
package syncapi

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"regexp"
	"strconv"
)

const maxBody = 48 * 1024
const maxPayload = 32 * 1024

var validID = regexp.MustCompile(`^[A-Za-z0-9_.:-]{1,128}$`)
var errConflict = errors.New("version_conflict")
var errMutationReuse = errors.New("mutation_id_reused")

type mutation struct {
	MutationID  string          `json:"mutation_id"`
	EntityType  string          `json:"entity_type"`
	EntityID    string          `json:"entity_id"`
	BaseVersion int64           `json:"base_version"`
	Operation   string          `json:"operation"`
	Payload     json.RawMessage `json:"payload,omitempty"`
}

type change struct {
	Cursor     int64           `json:"cursor"`
	MutationID string          `json:"mutation_id"`
	EntityType string          `json:"entity_type"`
	EntityID   string          `json:"entity_id"`
	Version    int64           `json:"version"`
	Operation  string          `json:"operation"`
	Payload    json.RawMessage `json:"payload,omitempty"`
}

type ack struct {
	Cursor     int64  `json:"cursor"`
	Version    int64  `json:"version"`
	MutationID string `json:"mutation_id"`
}

type store interface {
	push(context.Context, string, mutation, string) (ack, error)
	pull(context.Context, string, int64, int) ([]change, error)
}

type sqlStore struct{ db *sql.DB }

type Identity func(http.ResponseWriter, *http.Request) (string, bool)
type handler struct {
	store    store
	identity Identity
	logger   *slog.Logger
}

// Mount registers the transport using the same session verification as HDS auth.
func Mount(mux *http.ServeMux, db *sql.DB, identity Identity, logger *slog.Logger) {
	h := handler{store: sqlStore{db}, identity: identity, logger: logger}
	mux.HandleFunc("POST /api/v1/sync/push", h.push)
	mux.HandleFunc("GET /api/v1/sync/pull", h.pull)

	mux.HandleFunc("POST /api/v1/sync/devices/register", deviceRegistration(identity, logger, sqlDeviceRegistration(db)))
	mountActivity(mux, db, identity, logger)
	mux.HandleFunc("POST /api/v1/sync/journal", journalHandler(db, identity))
	mux.HandleFunc("POST /api/v1/sync/live", liveHandler(db, identity))
	mux.HandleFunc("POST /api/v1/sync/profile", appearanceHandler(db, identity))
}

func validate(m mutation) bool {
	if !validID.MatchString(m.MutationID) || !validID.MatchString(m.EntityID) || m.BaseVersion < 0 || m.BaseVersion > 9007199254740990 {
		return false
	}
	switch m.EntityType {
	case "habit", "habit_occurrence", "habit_completion", "habit_schedule_override", "habit_exception", "habit_archive":
	default:
		return false
	}
	switch m.Operation {
	case "delete":
		return len(m.Payload) == 0 || string(m.Payload) == "null"
	case "upsert":
		if len(m.Payload) == 0 || len(m.Payload) > maxPayload {
			return false
		}
		var obj map[string]json.RawMessage
		return json.Unmarshal(m.Payload, &obj) == nil && obj != nil
	default:
		return false
	}
}

func respond(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
func reject(w http.ResponseWriter, status int, code string) {
	respond(w, status, map[string]string{"error": code})
}
func (h handler) push(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	account, ok := h.identity(w, r)
	if !ok {
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, maxBody)
	var m mutation
	d := json.NewDecoder(r.Body)
	d.DisallowUnknownFields()
	if d.Decode(&m) != nil || d.Decode(new(any)) != io.EOF || !validate(m) {
		reject(w, 400, "invalid_mutation")
		return
	}
	if m.Operation == "delete" {
		m.Payload = nil
	}
	// Exact request identity is independent of whitespace after JSON encoding.
	// Retried clients must retain the same mutation ID and serialized payload.
	data, err := json.Marshal(m)
	if err != nil {
		reject(w, 400, "invalid_mutation")
		return
	}
	hash := fmt.Sprintf("%x", sha256.Sum256(data))
	a, err := h.store.push(r.Context(), account, m, hash)
	switch {
	case errors.Is(err, errConflict):
		respond(w, 409, map[string]any{"error": "version_conflict", "server_version": a.Version})
	case errors.Is(err, errMutationReuse):
		reject(w, 409, "mutation_id_reused")
	case err != nil:
		h.logger.Error("sync_failed", "operation", "push")
		reject(w, 500, "internal_error")
	default:
		respond(w, 200, a)
	}
}
func (h handler) pull(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	account, ok := h.identity(w, r)
	if !ok {
		return
	}
	after := int64(0)
	limit := 50
	q := r.URL.Query()
	if q.Has("after") {
		n, e := strconv.ParseInt(q.Get("after"), 10, 64)
		if e != nil || n < 0 {
			reject(w, 400, "invalid_cursor")
			return
		}
		after = n
	}
	if q.Has("limit") {
		n, e := strconv.Atoi(q.Get("limit"))
		if e != nil || n < 1 || n > 100 {
			reject(w, 400, "invalid_limit")
			return
		}
		limit = n
	}
	records, err := h.store.pull(r.Context(), account, after, limit+1)
	if err != nil {
		h.logger.Error("sync_failed", "operation", "pull")
		reject(w, 500, "internal_error")
		return
	}
	more := len(records) > limit
	if more {
		records = records[:limit]
	}
	next := after
	if len(records) > 0 {
		next = records[len(records)-1].Cursor
	}
	if records == nil {
		records = []change{}
	}
	respond(w, 200, map[string]any{"changes": records, "next_cursor": next, "has_more": more})
}

func (s sqlStore) push(ctx context.Context, account string, m mutation, hash string) (ack, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return ack{}, err
	}
	defer tx.Rollback()
	// Serializes commits for the same account; avoids skipping a late commit on pull.
	var locked string
	if err = tx.QueryRowContext(ctx, `SELECT id::text FROM accounts WHERE id=$1 FOR UPDATE`, account).Scan(&locked); err != nil {
		return ack{}, err
	}
	a := ack{MutationID: m.MutationID}
	var previousHash string
	err = tx.QueryRowContext(ctx, `SELECT cursor,version,request_hash FROM sync_changes WHERE account_id=$1 AND mutation_id=$2`, account, m.MutationID).Scan(&a.Cursor, &a.Version, &previousHash)
	if err == nil {
		if previousHash != hash {
			return ack{}, errMutationReuse
		}
		if err = tx.Commit(); err != nil {
			return ack{}, err
		}
		return a, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return ack{}, err
	}
	var version int64
	if err = tx.QueryRowContext(ctx, `SELECT COALESCE(MAX(version),0) FROM sync_changes WHERE account_id=$1 AND entity_type=$2 AND entity_id=$3`, account, m.EntityType, m.EntityID).Scan(&version); err != nil {
		return ack{}, err
	}
	if version != m.BaseVersion {
		return ack{Version: version}, errConflict
	}
	if err = tx.QueryRowContext(ctx, `SELECT COALESCE(MAX(cursor),0)+1 FROM sync_changes WHERE account_id=$1`, account).Scan(&a.Cursor); err != nil {
		return ack{}, err
	}
	a.Version = version + 1
	var payload any
	if m.Operation == "upsert" {
		payload = string(m.Payload)
	}
	if _, err = tx.ExecContext(ctx, `INSERT INTO sync_changes(account_id,cursor,mutation_id,request_hash,entity_type,entity_id,version,operation,payload) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9::jsonb)`, account, a.Cursor, m.MutationID, hash, m.EntityType, m.EntityID, a.Version, m.Operation, payload); err != nil {
		return ack{}, err
	}
	// Only acknowledge after PostgreSQL commits.
	if err = tx.Commit(); err != nil {
		return ack{}, err
	}
	return a, nil
}
func (s sqlStore) pull(ctx context.Context, account string, after int64, limit int) ([]change, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT cursor,mutation_id,entity_type,entity_id,version,operation,payload FROM sync_changes WHERE account_id=$1 AND cursor>$2 ORDER BY cursor LIMIT $3`, account, after, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var result []change
	for rows.Next() {
		var c change
		var payload []byte
		if err = rows.Scan(&c.Cursor, &c.MutationID, &c.EntityType, &c.EntityID, &c.Version, &c.Operation, &payload); err != nil {
			return nil, err
		}
		c.Payload = json.RawMessage(payload)
		result = append(result, c)
	}
	return result, rows.Err()
}
