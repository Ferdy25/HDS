# HDS V9.1 — Authentication API (local development)

Existing Flutter data and the V8 Docker volume are not modified or removed.
This patch adds migration `002_auth_sessions.sql`; do not edit earlier migrations.
The account API does not yet attach or upload any local habit or journal.

## Endpoints

All endpoints are under `/api/v1/auth`.

| Method | Route | Input |
|---|---|---|
| POST | /register | email, password, optional display_name |
| POST | /login | email, password |
| POST | /refresh | refresh_token |
| POST | /logout | refresh_token |
| GET | /me | Authorization: Bearer access token |
| PATCH | /me | Bearer token; display_name, bio |

Register returns 201, login and refresh return 200 with account, access_token,
refresh_token, token_type. Logout returns 204. Profile responses are account objects.
Passwords must contain 12–128 UTF-8 bytes; email uses normalized ASCII addresses.
Access tokens expire after at most 15 minutes; sessions have an absolute 30-day
lifetime. Refresh rotation requires serialized client refresh; replay of a used
token revokes its session, including if the original response was lost.
Login again after an ambiguous refresh failure. Refresh tokens are stored hashed.
The signing key is in the existing ignored `.env`; do not print or regenerate it.

## Resume or rerun verification

From backend:
```powershell
go get github.com/golang-jwt/jwt/v5@v5.4.0 golang.org/x/crypto@v0.60.0
go mod tidy
go fmt ./...
go test ./...
go vet ./...
docker compose config -q
docker compose up -d --build --wait --wait-timeout 180
powershell -NoProfile -ExecutionPolicy Bypass -File ".\scripts\test_auth.ps1"
```

This test creates disposable local accounts and restarts both containers. It
does not delete any database record or volume. Do not use real passwords.
No public exposure: host loopback only; HTTP for local development only.
Before a public deployment: TLS, verified email, password reset, robust per-IP
and per-account throttling, session/token cleanup, backup, and security review.
The current global login/register limit is a development safeguard, not a
production anti-abuse system. Account enumeration is possible via register 409.
Flutter authentication, secure mobile session storage, local data ownership and
migration, offline access policies, and sync are the next integration stage.
