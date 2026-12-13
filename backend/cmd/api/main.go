package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	_ "github.com/jackc/pgx/v5/stdlib"
	"hds.local/backend/internal/auth"
	"hds.local/backend/internal/config"
	"hds.local/backend/internal/database"
	"hds.local/backend/internal/httpapi"
)

func main() {
	if len(os.Args) == 2 && os.Args[1] == "healthcheck" {
		client := &http.Client{Timeout: 3 * time.Second}
		resp, err := client.Get("http://127.0.0.1:8080/readyz")
		if err != nil {
			os.Exit(1)
		}
		resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			os.Exit(1)
		}
		return
	}

	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	if err := run(logger); err != nil {
		logger.Error("service_failed", "error", err.Error())
		os.Exit(1)
	}
}

func run(logger *slog.Logger) error {
	cfg, err := config.Load()
	if err != nil {
		return err
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	db, err := sql.Open("pgx", cfg.DatabaseURL)
	if err != nil {
		return errors.New("database configuration invalid")
	}
	defer db.Close()
	db.SetMaxOpenConns(10)
	db.SetMaxIdleConns(5)
	db.SetConnMaxLifetime(30 * time.Minute)
	db.SetConnMaxIdleTime(5 * time.Minute)

	startupCtx, cancel := context.WithTimeout(ctx, 45*time.Second)
	defer cancel()
	// Docker services can start concurrently; wait for PostgreSQL with a bounded deadline.
	for {
		attemptCtx, attemptCancel := context.WithTimeout(startupCtx, 3*time.Second)
		pingErr := db.PingContext(attemptCtx)
		attemptCancel()
		if pingErr == nil {
			break
		}
		logger.Warn("database_not_ready", "retry", "1s")
		select {
		case <-startupCtx.Done():
			return errors.New("database connection failed; check credentials and database logs")
		case <-time.After(time.Second):
		}
	}
	if err := database.Migrate(startupCtx, db); err != nil {
		return fmt.Errorf("database migration failed: %w", err)
	}
	cancel()
	logger.Info("database_ready", "migrations", "applied")

	handler, err := auth.Mount(httpapi.New(db, logger), db, os.Getenv("HDS_AUTH_SIGNING_KEY"), logger)
	if err != nil {
		return err
	}
	server := &http.Server{
		Addr:              cfg.HTTPAddr,
		Handler:           handler,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      15 * time.Second,
		IdleTimeout:       60 * time.Second,
		MaxHeaderBytes:    1 << 20,
	}
	failed := make(chan error, 1)
	go func() {
		logger.Info("api_started", "address", cfg.HTTPAddr, "release", "V9.1")
		failed <- server.ListenAndServe()
	}()
	select {
	case err := <-failed:
		if errors.Is(err, http.ErrServerClosed) {
			return nil
		}
		return err
	case <-ctx.Done():
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if err := server.Shutdown(shutdownCtx); err != nil {
			_ = server.Close()
			return err
		}
		logger.Info("api_stopped")
		return nil
	}
}
