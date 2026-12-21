package syncapi

import (
	"context"
	"database/sql"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"regexp"
)

var installationID = regexp.MustCompile(`^[0-9a-f]{32}$`)

type registerDevice func(context.Context, string, string) error

func sqlDeviceRegistration(db *sql.DB) registerDevice {
	return func(ctx context.Context, account, id string) error {
		_, err := db.ExecContext(ctx, `INSERT INTO sync_devices (account_id,device_id,platform)
            VALUES ($1,$2,'android') ON CONFLICT (account_id,device_id)
            DO UPDATE SET last_seen_at=now()`, account, id)
		return err
	}
}

func deviceRegistration(identity Identity, logger *slog.Logger, register registerDevice) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		account, ok := identity(w, r)
		if !ok {
			return
		}
		r.Body = http.MaxBytesReader(w, r.Body, 1024)
		var body struct {
			DeviceID string `json:"device_id"`
		}
		decoder := json.NewDecoder(r.Body)
		decoder.DisallowUnknownFields()
		if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF || !installationID.MatchString(body.DeviceID) {
			reject(w, http.StatusBadRequest, "invalid_device")
			return
		}
		if err := register(r.Context(), account, body.DeviceID); err != nil {
			logger.Error("device_registration_failed")
			reject(w, http.StatusInternalServerError, "internal_error")
			return
		}
		respond(w, http.StatusOK, map[string]bool{"registered": true})
	}
}
