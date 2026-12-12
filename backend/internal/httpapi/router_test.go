package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
)

type fakePinger struct{ err error }

func (f fakePinger) PingContext(context.Context) error { return f.err }

func TestEndpoints(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	cases := []struct {
		name, method, path, key, value string
		dbErr                          error
		status                         int
	}{
		{"live", "GET", "/healthz", "status", "ok", errors.New("offline"), 200},
		{"ready", "GET", "/readyz", "status", "ready", nil, 200},
		{"not ready", "GET", "/readyz", "status", "not_ready", errors.New("offline"), 503},
		{"info", "GET", "/api/v1/info", "release", "V9.1", nil, 200},
		{"wrong method", "POST", "/readyz", "", "", nil, 405},
		{"not found", "GET", "/missing", "", "", nil, 404},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rr := httptest.NewRecorder()
			New(fakePinger{tc.dbErr}, logger).ServeHTTP(rr, httptest.NewRequest(tc.method, tc.path, nil))
			if rr.Code != tc.status {
				t.Fatalf("status=%d want=%d body=%s", rr.Code, tc.status, rr.Body.String())
			}
			if tc.key != "" {
				var body map[string]string
				if err := json.Unmarshal(rr.Body.Bytes(), &body); err != nil {
					t.Fatal(err)
				}
				if body[tc.key] != tc.value {
					t.Fatalf("response=%v", body)
				}
			}
			if rr.Header().Get("Cache-Control") != "no-store" {
				t.Fatal("missing cache-control")
			}
		})
	}
}

func TestHealthIsGET(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	rr := httptest.NewRecorder()
	New(fakePinger{}, logger).ServeHTTP(rr, httptest.NewRequest(http.MethodGet, "/healthz", nil))
	if rr.Code != http.StatusOK {
		t.Fatal(rr.Code)
	}
}
