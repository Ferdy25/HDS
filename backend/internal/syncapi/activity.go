package syncapi

import (
	"context"
	"database/sql"
	"encoding/json"
	"log/slog"
	"net/http"
	"time"
)

type activityRow struct {
	Day        string `json:"day"`
	EntityType string `json:"entity_type"`
	Operation  string `json:"operation"`
	Total      int64  `json:"total"`
}
type activityRead func(context.Context, string, time.Time, time.Time) ([]activityRow, error)

func sqlActivity(db *sql.DB) activityRead {
	return func(ctx context.Context, account string, start, end time.Time) ([]activityRow, error) {
		rows, err := db.QueryContext(ctx, `SELECT to_char(event_day,'YYYY-MM-DD'),entity_type,operation,total
  FROM sync_activity_daily WHERE account_id=$1 AND event_day >= $2::date AND event_day < $3::date
  ORDER BY event_day,entity_type,operation`, account, start.Format("2006-01-02"), end.Format("2006-01-02"))
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		result := make([]activityRow, 0)
		for rows.Next() {
			var row activityRow
			if err := rows.Scan(&row.Day, &row.EntityType, &row.Operation, &row.Total); err != nil {
				return nil, err
			}
			result = append(result, row)
		}
		return result, rows.Err()
	}
}

func activityHandler(identity Identity, logger *slog.Logger, read activityRead, now func() time.Time) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		account, ok := identity(w, r)
		if !ok {
			return
		}
		q := r.URL.Query()
		days := 7
		// Never accept an account identifier from the caller.
		for key, values := range q {
			if key != "days" || len(values) != 1 {
				w.WriteHeader(400)
				_ = json.NewEncoder(w).Encode(map[string]string{"error": "invalid_query"})
				return
			}
		}
		switch q.Get("days") {
		case "", "7":
		case "30":
			days = 30
		default:
			w.WriteHeader(400)
			_ = json.NewEncoder(w).Encode(map[string]string{"error": "invalid_days"})
			return
		}
		utc := now().UTC()
		today := time.Date(utc.Year(), utc.Month(), utc.Day(), 0, 0, 0, 0, time.UTC)
		end := today.AddDate(0, 0, 1)
		start := end.AddDate(0, 0, -days)
		rows, err := read(r.Context(), account, start, end)
		if err != nil {
			logger.Error("sync_activity_read_failed")
			w.WriteHeader(500)
			_ = json.NewEncoder(w).Encode(map[string]string{"error": "internal_error"})
			return
		}
		if rows == nil {
			rows = []activityRow{}
		}
		_ = json.NewEncoder(w).Encode(struct {
			Timezone     string        `json:"timezone"`
			Metric       string        `json:"metric"`
			Start        string        `json:"start_day"`
			EndExclusive string        `json:"end_day_exclusive"`
			Rows         []activityRow `json:"rows"`
		}{"UTC", "durable_sync_mutations", start.Format("2006-01-02"), end.Format("2006-01-02"), rows})
	}
}

func mountActivity(mux *http.ServeMux, db *sql.DB, identity Identity, logger *slog.Logger) {
	mux.HandleFunc("GET /api/v1/analytics/sync-activity", activityHandler(identity, logger, sqlActivity(db), time.Now))
}
