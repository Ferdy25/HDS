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

func TestAccountJournalRecoveryProofAndValidation(t *testing.T) {
	key := make([]byte, 32)
	a := "00000000-0000-0000-0000-000000000001"
	b := "00000000-0000-0000-0000-000000000002"
	if accountJournalProof(a, key) != "60bc8543aee13b97b97937c3b54de480a994b111c5d3db58f99c0751e0e5bb44" {
		t.Fatalf("proof mismatch: %s", accountJournalProof(a, key))
	}
	if accountJournalProof(a, key) == accountJournalProof(b, key) {
		t.Fatal("account binding lost")
	}
	for _, n := range []int{0, 1, 31, 32, 33, 128} {
		if (journalOp{Op: "recover", Key: make([]byte, n)}).valid() != (n == 0 || n == 32) {
			t.Fatalf("key length %d validation", n)
		}
	}
	w := httptest.NewRecorder()
	journalHandler(nil, func(w http.ResponseWriter, r *http.Request) (string, bool) { w.WriteHeader(401); return "", false })(w, httptest.NewRequest("POST", "/api/v1/sync/journal", strings.NewReader(`{"op":"recover"}`)))
	if w.Code != 401 || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("recovery must require identity and prohibit caching")
	}
}

func TestPersonalDriveReferenceLimits(t *testing.T) {
 id := "hds-book-" + strings.Repeat("a", 32)
 blob := strings.Repeat("b", 32)
 first := "drive-file-0001"
 second := "drive-file-0002"
 for _, tc := range []struct {
  ref blobRef
  ok bool
 }{
  {blobRef{Blob:blob,N:9,Drive:[]string{first,second}},true},
  {blobRef{Blob:blob,N:9,Drive:[]string{first}},false},
  {blobRef{Blob:blob,N:9,Drive:[]string{first,first}},false},
  {blobRef{Blob:blob,N:1,Drive:[]string{"https://wrong.example/"}},false},
  {blobRef{Blob:blob,N:1},true},
 } {
  q:=journalOp{Op:"commit",Doc:id,Refs:[]blobRef{tc.ref},DriveID:"123456"}
  if q.valid()!=tc.ok {t.Fatalf("invalid Drive ref validation: %+v",tc)}
 }
 if !(journalOp{Op:"drive_bind",DriveID:"valid-id_123"}).valid() {t.Fatal("valid bind rejected")}
 if (journalOp{Op:"drive_bind",DriveID:"https://bad"}).valid() {t.Fatal("invalid bind accepted")}
}
