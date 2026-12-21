package syncapi

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestDeviceRegistrationScopeAndValidation(t *testing.T) {
	calls := 0
	id := strings.Repeat("a", 32)
	authenticated := true
	h := deviceRegistration(func(w http.ResponseWriter, r *http.Request) (string, bool) {
		if !authenticated {
			reject(w, 401, "unauthorized")
			return "", false
		}
		return "session-owner", true
	}, slog.New(slog.NewTextHandler(io.Discard, nil)), func(_ context.Context, owner, got string) error {
		calls++
		if owner != "session-owner" || got != id {
			t.Fatal("wrong scope")
		}
		return nil
	})
	for _, tc := range []struct {
		auth   bool
		body   string
		status int
	}{
		{false, `{"device_id":"` + id + `"}`, 401},
		{true, `{"device_id":"bad"}`, 400},
		{true, `{"device_id":"` + id + `","account_id":"victim"}`, 400},
		{true, `{"device_id":"` + id + `"} {}`, 400},
		{true, `{"device_id":"` + id + `"}`, 200},
		{true, `{"device_id":"` + id + `"}`, 200},
	} {
		authenticated = tc.auth
		w := httptest.NewRecorder()
		h(w, httptest.NewRequest("POST", "/api/v1/sync/devices/register", strings.NewReader(tc.body)))
		if w.Code != tc.status {
			t.Fatalf("got %d want %d", w.Code, tc.status)
		}
	}
	if calls != 2 {
		t.Fatal("invalid request reached persistence")
	}
}

func TestDeviceRegistrationDoesNotAckFailure(t *testing.T) {
	h := deviceRegistration(func(http.ResponseWriter, *http.Request) (string, bool) { return "owner", true }, slog.New(slog.NewTextHandler(io.Discard, nil)), func(context.Context, string, string) error { return errors.New("db failed") })
	w := httptest.NewRecorder()
	h(w, httptest.NewRequest("POST", "/api/v1/sync/devices/register", strings.NewReader(`{"device_id":"`+strings.Repeat("b", 32)+`"}`)))
	if w.Code != 500 || strings.Contains(w.Body.String(), "registered") {
		t.Fatal("false ack")
	}
}
