package syncapi

import (
	"bytes"
	"database/sql"
	"encoding/json"
	"errors"
	"image"
	_ "image/gif"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"net/http"
)

type appearanceRequest struct {
	Revision int64                      `json:"revision"`
	Seed     map[string]json.RawMessage `json:"seed"`
	Edits    map[string]json.RawMessage `json:"edits"`
}

func validAppearance(fields map[string]json.RawMessage) bool {
	for key, raw := range fields {
		switch key {
		case "color":
			var color uint32
			if json.Unmarshal(raw, &color) != nil || color>>24 != 255 {
				return false
			}
		case "avatar", "banner":
			if string(raw) == "null" {
				continue
			}
			var data []byte
			if len(raw) < 3 || raw[0] != '"' || json.Unmarshal(raw, &data) != nil || len(data) > 4<<20 || len(data) < 12 {
				return false
			}
			if http.DetectContentType(data) == "image/webp" {
				if len(data) < 30 || string(data[12:16]) != "VP8 " && string(data[12:16]) != "VP8L" && string(data[12:16]) != "VP8X" {
					return false
				}
				continue
			}
			info, _, err := image.DecodeConfig(bytes.NewReader(data))
			if err != nil || info.Width < 1 || info.Height < 1 || info.Width > 8192 || info.Height > 8192 || info.Width*info.Height > 24000000 {
				return false
			}
		default:
			return false
		}
	}
	return true
}

func appearanceHandler(db *sql.DB, identity Identity) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		account, ok := identity(w, r)
		if !ok {
			return
		}
		var in appearanceRequest
		dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 12<<20))
		dec.DisallowUnknownFields()
		if dec.Decode(&in) != nil || dec.Decode(new(any)) != io.EOF || in.Revision < 0 ||
			(in.Revision != 0 && len(in.Seed) != 0) || !validAppearance(in.Seed) || !validAppearance(in.Edits) {
			reject(w, 400, "invalid_appearance")
			return
		}
		var revision int64
		var value []byte
		var err error
		if len(in.Seed)+len(in.Edits) == 0 {
			err = db.QueryRowContext(r.Context(), `SELECT revision, CASE WHEN revision=$2 THEN NULL ELSE appearance END
				FROM profile_appearance WHERE account_id=$1`, account, in.Revision).Scan(&revision, &value)
			if errors.Is(err, sql.ErrNoRows) {
				err = nil
			}
		} else {
			// Only fill missing fields from pre-sync devices. An explicit edit wins
			// over a seed, including a saved deletion. PostgreSQL locks just this row.
			if in.Seed == nil {
				in.Seed = map[string]json.RawMessage{}
			}
			if in.Edits == nil {
				in.Edits = map[string]json.RawMessage{}
			}
			seed, _ := json.Marshal(in.Seed)
			edits, _ := json.Marshal(in.Edits)
			err = db.QueryRowContext(r.Context(), `INSERT INTO profile_appearance AS p(account_id,appearance)
				VALUES ($1,$2::jsonb || $3::jsonb)
				ON CONFLICT (account_id) DO UPDATE SET
					appearance=$2::jsonb || p.appearance || $3::jsonb,
					revision=p.revision+1
				RETURNING revision,appearance`, account, string(seed), string(edits)).Scan(&revision, &value)
		}
		if err != nil {
			reject(w, 500, "appearance_unavailable")
			return
		}
		respond(w, 200, map[string]any{"revision": revision, "appearance": json.RawMessage(value)})
	}
}
