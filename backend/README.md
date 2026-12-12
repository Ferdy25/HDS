# HDS Backend — V8 Foundation

Local development only. Go REST API with PostgreSQL, Docker Compose, pgx, database migrations, and health/readiness checks.

## Start

From this directory, ensure `.env` exists (the V8 installer generates random hexadecimal passwords). Do not commit it.

```powershell
go mod tidy
go fmt ./...
go test ./...
go vet ./...
docker compose config -q
docker compose up -d --build --wait --wait-timeout 180
docker compose ps
Invoke-RestMethod http://127.0.0.1:8080/healthz
Invoke-RestMethod http://127.0.0.1:8080/readyz
Invoke-RestMethod http://127.0.0.1:8080/api/v1/info
```

If using a custom `HDS_API_PORT`, use that port instead of 8080.
`docker compose logs --tail=100 api db` displays troubleshooting logs.
`docker compose down` stops services while retaining the database volume.
Do not run `docker compose down -v` unless intentionally deleting the server database.

## Database

The admin initializes the non-superuser application role on the first start of an empty volume. The application runs versioned migrations under an advisory lock in a transaction. Migration files are immutable once applied. A named Docker volume persists data. The initial `accounts` table is a foundation for V9 authentication; no account API is exposed yet.

## Boundaries

No Flutter files are changed. No registration, login, refresh token, sync, analytics, or public HTTPS deployment yet. The API is bound to host loopback, and PostgreSQL is not published to the host. HTTP and database connections without TLS are for this isolated local development configuration only. Review TLS, credential management, authorization, backups, and dependency vulnerabilities before deployment. Do not regenerate `.env` while retaining the existing database volume; credentials will no longer match.
