package syncapi

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestAppearanceNoCrossAccountInput(t *testing.T) {
	handler := appearanceHandler(nil, func(w http.ResponseWriter, r *http.Request) (string, bool) {
		if r.Header.Get("Authorization") == "" {
			reject(w, http.StatusUnauthorized, "unauthorized")
			return "", false
		}
		return "test", true
	})
	w := httptest.NewRecorder()
	handler(w, httptest.NewRequest("POST", "/api/v1/sync/profile", strings.NewReader("{}")))
	if w.Code != http.StatusUnauthorized {
		t.Fatal(w.Code)
	}
	for _, body := range []string{
		`{"account_id":"someone"}`, `{"revision":-1}`, `{"edits":{"avatar":"AAAA"}}`,
		`{"edits":{"extra":null}}`, `{"edits":{"color":0}}`, `{"revision":2,"seed":{"avatar":null}}`,
	} {
		req := httptest.NewRequest("POST", "/api/v1/sync/profile", strings.NewReader(body))
		req.Header.Set("Authorization", "test")
		w = httptest.NewRecorder()
		handler(w, req)
		if w.Code != http.StatusBadRequest {
			t.Errorf("unexpected %d for %s", w.Code, body)
		}
	}
}

func TestAppearanceFields(t *testing.T) {
	var fields map[string]json.RawMessage
	err := json.Unmarshal([]byte(`{"avatar":null,"color":4281549909,"banner":"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="}`), &fields)
	if err != nil || !validAppearance(fields) {
		t.Fatal("valid image, deletion and color should be accepted")
	}
}
