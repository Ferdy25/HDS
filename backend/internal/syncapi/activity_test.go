package syncapi

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestActivityAuthAndScope(t *testing.T) {
	calls := 0
	identity := func(w http.ResponseWriter, r *http.Request) (string, bool) {
		if r.Header.Get("Authorization") != "test" {
			w.WriteHeader(401)
			return "", false
		}
		return "account-A", true
	}
	now := func() time.Time { return time.Date(2026, 12, 16, 23, 0, 0, 0, time.UTC) }
	read := func(_ context.Context, account string, start, end time.Time) ([]activityRow, error) {
		calls++
		if account != "account-A" || start.Format("2006-01-02") != "2026-12-10" || end.Format("2006-01-02") != "2026-12-17" {
			t.Fatalf("wrong query scope: %s %s %s", account, start, end)
		}
		return []activityRow{{"2026-12-16", "habit", "upsert", 3}}, nil
	}
	h := activityHandler(identity, slog.New(slog.NewTextHandler(io.Discard, nil)), read, now)
	for _, tc := range []struct {
		path   string
		auth   bool
		status int
	}{{"/", false, 401}, {"/?account_id=other", true, 400}, {"/?days=7&days=30", true, 400}, {"/?days=365", true, 400}, {"/?days=7", true, 200}} {
		r := httptest.NewRequest("GET", tc.path, nil)
		if tc.auth {
			r.Header.Set("Authorization", "test")
		}
		w := httptest.NewRecorder()
		h(w, r)
		if w.Code != tc.status {
			t.Fatalf("%s: %d", tc.path, w.Code)
		}
		if w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("missing cache guard")
		}
		if w.Code == 200 {
			var result struct {
				Rows []activityRow `json:"rows"`
			}
			if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || len(result.Rows) != 1 || result.Rows[0].Total != 3 {
				t.Fatalf("wrong body %s", w.Body.String())
			}
		}
	}
	if calls != 1 {
		t.Fatalf("calls=%d", calls)
	}
}
func TestActivityEmptyAndError(t *testing.T) {
	identity := func(http.ResponseWriter, *http.Request) (string, bool) { return "account-A", true }
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	for _, fail := range []bool{false, true} {
		read := func(context.Context, string, time.Time, time.Time) ([]activityRow, error) {
			if fail {
				return nil, errors.New("private database error")
			}
			return nil, nil
		}
		w := httptest.NewRecorder()
		activityHandler(identity, logger, read, time.Now)(w, httptest.NewRequest("GET", "/?days=30", nil))
		if fail {
			if w.Code != 500 || w.Body.String() != "{\"error\":\"internal_error\"}\n" {
				t.Fatalf("unexpected error: %s", w.Body.String())
			}
		} else {
			var result struct {
				Rows []activityRow `json:"rows"`
			}
			if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil || result.Rows == nil || len(result.Rows) != 0 {
				t.Fatalf("unexpected empty response: %s", w.Body.String())
			}
		}
	}
}
