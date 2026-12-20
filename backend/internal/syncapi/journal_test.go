package syncapi

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestJournalLimits(t *testing.T) {
	id := "hds-book-" + strings.Repeat("a", 32)
	blob := strings.Repeat("1", 32)
	good := blobRef{Blob: blob, N: 2}
	for _, q := range []journalOp{
		{Op: "init", Proof: "123"},
		{Op: "put", Doc: id, Blob: blob, Seq: -1, Data: make([]byte, 48)},
		{Op: "put", Doc: id, Blob: blob, Seq: 0, Data: make([]byte, 524321)},
		{Op: "commit", Doc: id, Refs: []blobRef{good, good}},
		{Op: "commit", Doc: id, Refs: []blobRef{{Blob: blob, N: 0}}},
		{Op: "get", Doc: "other", Blob: blob},
	} {
		if q.valid() {
			t.Fatalf("accepted invalid %s", q.Op)
		}
	}
	if !(journalOp{Op: "commit", Doc: id, Refs: []blobRef{good}}).valid() {
		t.Fatal("valid commit rejected")
	}
}
func TestJournalChecksIdentityBeforeReadingAndRejectsAccountOverrides(t *testing.T) {
	for _, allowed := range []bool{false, true} {
		w := httptest.NewRecorder()
		req := httptest.NewRequest("POST", "/api/v1/sync/journal", strings.NewReader("{\"op\":\"list\",\"account\":\"other\"}"))
		journalHandler(nil, func(w http.ResponseWriter, r *http.Request) (string, bool) {
			if !allowed {
				w.WriteHeader(401)
			}
			return "account", allowed
		})(w, req)
		if allowed && w.Code != 400 || !allowed && w.Code != 401 {
			t.Fatalf("unexpected status %d", w.Code)
		}
	}
}
