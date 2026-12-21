package syncapi

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"time"
)

type liveItem struct {
	ID    string         `json:"id"`
	Habit string         `json:"habit"`
	Day   string         `json:"day"`
	State string         `json:"state"`
	Stamp int64          `json:"stamp"`
	Data  map[string]any `json:"data"`
}

func (v liveItem) valid() bool {
	if len(v.ID) < 1 || len(v.ID) > 220 || len(v.Habit) < 1 || len(v.Habit) > 160 || v.Stamp < 1 || v.Stamp > time.Now().Add(24*time.Hour).UnixMicro() {
		return false
	}
	if _, err := time.Parse("2006-01-02", v.Day); err != nil {
		return false
	}
	switch v.State {
	case "completed", "inProgress", "recovery", "failed", "missed", "skipped", "scheduled", "rescheduled":
	default:
		return false
	}
	for k, x := range v.Data {
		if x == nil {
			continue
		}
		switch k {
		case "title", "category", "priority", "completionType", "recoveryFromStatus":
			if s, ok := x.(string); !ok || len(s) > 2048 {
				return false
			}
		case "focusStartedAt", "focusEndsAt", "focusBreakUntil":
			if s, ok := x.(string); !ok || len(s) > 50 {
				return false
			}
		case "startHour", "startMinute", "duration", "creditedMinutes", "actualDurationMinutes", "originalDurationMinutes", "sessionDurationMinutes", "smallStepMinutes", "focusBreakDurationMs":
			if n, ok := x.(float64); !ok || n < 0 || n > 86400000 || n != float64(int(n)) {
				return false
			}
		default:
			return false
		}
	}
	return v.Data != nil
}
func replacesLive(v, old liveItem) bool {
	if old.State == "completed" {
		return false
	}
	if v.State == "completed" {
		return true
	}
	if v.State == "missed" && old.State != "scheduled" && old.State != "rescheduled" {
		return false
	}
	if old.State == "missed" && (v.State == "inProgress" || v.State == "recovery" || v.State == "failed" || v.State == "skipped") {
		return true
	}
	return v.Stamp > old.Stamp
}
func liveHandler(db *sql.DB, identity Identity) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		account, ok := identity(w, r)
		if !ok {
			return
		}
		var q struct {
			After   int64      `json:"after"`
			Changes []liveItem `json:"changes"`
		}
		dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 256*1024))
		dec.DisallowUnknownFields()
		if dec.Decode(&q) != nil || dec.Decode(new(any)) != io.EOF || q.After < 0 || len(q.Changes) > 24 {
			reject(w, 400, "invalid_request")
			return
		}
		for _, v := range q.Changes {
			if !v.valid() {
				reject(w, 400, "invalid_progress")
				return
			}
		}
		ctx, cancel := context.WithTimeout(r.Context(), 10*time.Second)
		defer cancel()
		result, err := exchangeLive(ctx, db, account, q.After, q.Changes)
		if err != nil {
			reject(w, 503, "live_unavailable")
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		respond(w, 200, result)
	}
}
func exchangeLive(ctx context.Context, db *sql.DB, a string, after int64, changes []liveItem) (any, error) {
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback()
	ack := []liveItem{}
	if len(changes) > 0 {
		// Serialize writes before reserving revisions, including concurrent first uploads.
		if _, err = tx.ExecContext(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1, 129))", a); err != nil {
			return nil, err
		}
		for _, v := range changes {
			var old liveItem
			var raw []byte
			err = tx.QueryRowContext(ctx, "SELECT payload FROM habit_live WHERE account_id=$1 AND occurrence=$2", a, v.ID).Scan(&raw)
			if err == nil {
				if err = json.Unmarshal(raw, &old); err != nil {
					return nil, err
				}
				if !replacesLive(v, old) {
					ack = append(ack, old)
					continue
				}
			} else if !errors.Is(err, sql.ErrNoRows) {
				return nil, err
			}
			raw, err = json.Marshal(v)
			if err != nil {
				return nil, err
			}
			_, err = tx.ExecContext(ctx, "INSERT INTO habit_live(account_id,occurrence,payload) VALUES($1,$2,$3::jsonb) ON CONFLICT(account_id,occurrence) DO UPDATE SET version=excluded.version,payload=excluded.payload", a, v.ID, string(raw))
			if err != nil {
				return nil, err
			}
			ack = append(ack, v)
		}
	}
	rows, err := tx.QueryContext(ctx, "SELECT version,payload FROM habit_live WHERE account_id=$1 AND version>$2 ORDER BY version LIMIT 60", a, after)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	updates := []json.RawMessage{}
	for rows.Next() {
		var raw []byte
		if err = rows.Scan(&after, &raw); err != nil {
			return nil, err
		}
		updates = append(updates, raw)
	}
	if err = rows.Err(); err != nil {
		return nil, err
	}
	return map[string]any{"ack": ack, "updates": updates, "after": after}, tx.Commit()
}
