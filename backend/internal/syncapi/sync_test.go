package syncapi

import (
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

type fakeStore struct {
	owner   string
	calls   int
	result  ack
	err     error
	changes []change
	after   int64
	limit   int
}

func (s *fakeStore) push(_ context.Context, owner string, m mutation, hash string) (ack, error) {
	s.owner = owner
	s.calls++
	return s.result, s.err
}
func (s *fakeStore) pull(_ context.Context, owner string, after int64, limit int) ([]change, error) {
	s.owner = owner
	s.calls++
	s.after = after
	s.limit = limit
	return s.changes, s.err
}
func testHandler(s *fakeStore, authenticated bool) handler {
	return handler{store: s, logger: slog.New(slog.NewTextHandler(io.Discard, nil)), identity: func(w http.ResponseWriter, r *http.Request) (string, bool) {
		if !authenticated {
			reject(w, 401, "unauthorized")
			return "", false
		}
		return "owner-from-session", true
	}}
}

const validBody = `{"mutation_id":"m1","entity_type":"habit","entity_id":"h1","base_version":0,"operation":"upsert","payload":{"title":"Read"}}`

func TestPushAuthenticationAndOwner(t *testing.T) {
	s := &fakeStore{result: ack{Cursor: 1, Version: 1, MutationID: "m1"}}
	for _, authenticated := range []bool{false, true} {
		h := testHandler(s, authenticated)
		w := httptest.NewRecorder()
		h.push(w, httptest.NewRequest("POST", "/api/v1/sync/push", strings.NewReader(validBody)))
		if !authenticated {
			if w.Code != 401 || s.calls != 0 {
				t.Fatal("unauthorized write")
			}
		} else {
			if w.Code != 200 || s.owner != "owner-from-session" || s.calls != 1 {
				t.Fatal("wrong scope or acknowledgement")
			}
		}
	}
}
func TestRejectInvalidMutations(t *testing.T) {
	for _, body := range []string{strings.Replace(validBody, `"habit"`, `"journal"`, 1), strings.Replace(validBody, `"base_version":0`, `"base_version":-1`, 1), strings.Replace(validBody, `"payload":{"title":"Read"}`, `"payload":[]`, 1), strings.Replace(validBody, `"payload":{"title":"Read"}`, `"account_id":"someone-else","payload":{"title":"Read"}`, 1), validBody + ` {}`, strings.Repeat("x", maxBody+1)} {
		s := &fakeStore{}
		h := testHandler(s, true)
		w := httptest.NewRecorder()
		h.push(w, httptest.NewRequest("POST", "/api/v1/sync/push", strings.NewReader(body)))
		if w.Code != 400 || s.calls != 0 {
			t.Fatalf("invalid body accepted: %d", w.Code)
		}
	}
}
func TestConflictAndMutationReuse(t *testing.T) {
	for _, err := range []error{errConflict, errMutationReuse} {
		s := &fakeStore{err: err, result: ack{Version: 3}}
		h := testHandler(s, true)
		w := httptest.NewRecorder()
		h.push(w, httptest.NewRequest("POST", "/api/v1/sync/push", strings.NewReader(validBody)))
		if w.Code != 409 || !strings.Contains(w.Body.String(), err.Error()) {
			t.Fatal(w.Body.String())
		}
	}
}
func TestPullPaginationAndScope(t *testing.T) {
	s := &fakeStore{changes: []change{{Cursor: 4}, {Cursor: 5}}}
	h := testHandler(s, true)
	w := httptest.NewRecorder()
	h.pull(w, httptest.NewRequest("GET", "/api/v1/sync/pull?after=3&limit=1", nil))
	var result struct {
		Changes []change `json:"changes"`
		Next    int64    `json:"next_cursor"`
		More    bool     `json:"has_more"`
	}
	if e := json.Unmarshal(w.Body.Bytes(), &result); e != nil || w.Code != 200 || result.Next != 4 || !result.More || len(result.Changes) != 1 || s.owner != "owner-from-session" || s.after != 3 || s.limit != 2 {
		t.Fatal(w.Body.String())
	}
}
func TestPullInvalidCursor(t *testing.T) {
	s := &fakeStore{}
	h := testHandler(s, true)
	for _, url := range []string{"/api/v1/sync/pull?after=-1", "/api/v1/sync/pull?limit=101"} {
		w := httptest.NewRecorder()
		h.pull(w, httptest.NewRequest("GET", url, nil))
		if w.Code != 400 || s.calls != 0 {
			t.Fatal("invalid pagination accepted")
		}
	}
}
