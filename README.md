# HDS — Hybrid Discipline System

HDS is an offline-first habit management and self-discipline application built with Flutter. It combines scheduled habits, focus sessions, Android app locking, anti-procrastination interventions, personal accountability, progress analytics and creative journaling.

Repository: [Ferdy25/HDS](https://github.com/Ferdy25/HDS) · Branch: `Main`

## Features

- Habit creation, editing, recurring schedules, reminders and history.
- Focus sessions, app locking and anti-procrastination interventions on supported Android devices.
- Personal accountability, progress dashboards and rule-based recommendations.
- Creative journal with notebooks, whiteboards, text, sticky notes, drawing tools, highlighters, stamps and media.
- Guest mode, account authentication and account-scoped synchronization.
- Offline local persistence and activity logging for analytics.

## Technology and architecture

| Layer | Technology |
| --- | --- |
| UI | Flutter / Dart |
| Presentation | MVVM, Riverpod state management and dependency injection |
| Domain | Entities, use cases and repository contracts |
| Data | Repository implementations, local and remote data sources |
| Local storage | Drift / SQLite |
| Backend | Go HTTP API |
| Server database | PostgreSQL 17 |
| Development deployment | Docker Compose |
| Native integration | Android / Kotlin |

```text
User → Flutter View ↔ Riverpod ViewModel
                          ↓
                 Domain / Use cases
                          ↓
                     Repository
                     /        \
             Drift / SQLite   Go HTTP API
                                    ↓
                               PostgreSQL
```

The View renders state and captures interactions. The ViewModel coordinates operations and exposes reactive state. Repositories manage persistence and synchronization. Local data supports offline operation; authenticated synchronization uses the backend when connectivity is available. Activity events support analytics processing. Native Android services provide operating-system-level functionality.

## 1. Prerequisites

- Git and Flutter SDK compatible with the current `pubspec.yaml` (development baseline: Flutter 3.47.9 / Dart 3.13.7).
- Android Studio, Android SDK, platform-tools (ADB), and a compatible JDK for Android builds.
- Android emulator or physical Android device with USB debugging enabled; Chrome for web testing.
- Docker Engine or Docker Desktop with Docker Compose v2 for backend testing.
- Go matching `backend/go.mod` for running Go tests outside Docker.
- Windows PowerShell for the optional `hds.cmd` launcher. Windows Developer Mode may be needed for Flutter plugin symlinks.

Run `flutter doctor -v` and resolve issues for your target platform before continuing.

## 2. Clone and install dependencies

```bash
git clone --branch Main https://github.com/Ferdy25/HDS.git
cd HDS
flutter pub get
flutter devices
```

If the repository is private, obtain access from the owner first. Run frontend commands from the repository root unless stated otherwise.

## 3. Start the backend (for account and sync testing)

Local guest features can be tested without configuring Google OAuth or SMTP. Start the backend for authenticated and cross-device workflows.

Create `backend/.env` from `backend/.env.example` if it does not already exist:

```bash
# Git Bash / macOS / Linux
cp -n backend/.env.example backend/.env
```

On PowerShell:

```powershell
if (!(Test-Path backend/.env)) { Copy-Item backend/.env.example backend/.env }
```

Edit `backend/.env` and supply the following settings. Replace all placeholders with your own values; use URL-safe random hexadecimal passwords for the database connection string and a strong random signing key.

```dotenv
POSTGRES_ADMIN_PASSWORD=REPLACE_WITH_RANDOM_HEX
POSTGRES_APP_PASSWORD=REPLACE_WITH_DIFFERENT_RANDOM_HEX
HDS_AUTH_SIGNING_KEY=REPLACE_WITH_LONG_RANDOM_HEX
HDS_API_PORT=8080
HDS_SMTP_HOST=
HDS_SMTP_PORT=587
HDS_SMTP_USER=
HDS_SMTP_PASSWORD=
HDS_SMTP_FROM=
HDS_GOOGLE_CLIENT_ID=
```

For example, generate three independent values with `openssl rand -hex 32` (run once per value), if OpenSSL is installed. Keep the signing key stable across restarts. Do not overwrite an existing working environment file.

SMTP is needed for email verification flows; configure a valid SMTP account and sender. Google sign-in requires your own OAuth configuration, including the Android package/signing certificate and the appropriate web client and authorized origins. Set the backend Google client ID and pass the matching client ID to Flutter using `--dart-define=HDS_GOOGLE_CLIENT_ID=YOUR_CLIENT_ID`. These integrations are not needed for local guest testing.

From the repository root:

```bash
cd backend
docker compose up -d --build
docker compose ps
docker compose logs --tail=100 api
curl http://127.0.0.1:8080/healthz
curl http://127.0.0.1:8080/readyz
cd ..
```

Wait for the database and API to become healthy. The Compose configuration initializes the database role and uses a persistent PostgreSQL volume. The API is bound to host loopback by default; it is not exposed to the LAN. If you change `HDS_API_PORT`, adjust the commands and client URLs accordingly.

## 4. Run the frontend

### Windows convenience launcher

From the repository root in PowerShell:

```powershell
.\hds.cmd hp   # Physical Android device
.\hds.cmd emu  # Android emulator
.\hds.cmd web  # Web
```

The launcher delegates to `tool/hds_run.ps1`. Inspect that script for its device selection and environment requirements. Use the manual commands below if the launcher is unsuitable for your machine.

### Android emulator

Start an Android Studio emulator, then run:

```bash
flutter devices
flutter run -d <device-id> --dart-define=HDS_API_BASE_URL=http://10.0.2.2:8080
```

Replace `<device-id>` with the actual Flutter device ID. `10.0.2.2` is the standard Android Studio emulator alias for the host loopback interface.

### Physical Android device (USB)

Enable USB debugging, connect the device and approve the debugging prompt. With the backend running on the same computer:

```bash
adb devices
adb reverse tcp:8080 tcp:8080
flutter devices
flutter run -d <device-id> --dart-define=HDS_API_BASE_URL=http://127.0.0.1:8080
```

If multiple Android devices are connected, use `adb -s <serial> reverse tcp:8080 tcp:8080`. Re-establish the reverse mapping after reconnecting if necessary. A phone's localhost normally refers to the phone itself; ADB reverse forwards the connection to the development computer. Direct Wi-Fi access will not work with the default loopback-only Docker binding.

### Web

```bash
flutter run -d chrome --dart-define=HDS_API_BASE_URL=http://127.0.0.1:8080
```

Web account operations require the backend to allow the browser origin. Google sign-in also requires an authorized origin matching the actual development URL. Android-specific app locking, accessibility services and native reminder behavior are not available in the browser.

## 5. Android permissions

Grant permissions when requested for the relevant feature:

- Notifications and alarms/reminders for scheduled habit notifications.
- HDS Accessibility Service for app locking, anti-procrastination interventions and external focus banners.

Availability depends on Android version, device settings and manufacturer restrictions. Core local habit and journal features do not require enabling app locking.

## 6. Testing

From the repository root:

```bash
flutter analyze
flutter test
flutter build apk --debug
flutter build web --debug
```

Backend tests (requires compatible Go SDK):

```bash
cd backend
go test ./...
cd ..
```

Manual smoke test: enter Guest Mode, create a habit, complete it, create a notebook, add text and drawing, close and reopen the document, and verify persistence. With authentication configured, test sync using the same account on two devices and verify that logging out isolates account data from guest data. Test Android permissions on a physical device separately.

## 7. Troubleshooting

| Issue | Suggested check |
| --- | --- |
| Flutter SDK mismatch | Check `flutter --version` and the SDK constraint in `pubspec.yaml`. |
| No Android device | Run `adb devices` and `flutter devices`; authorize USB debugging. |
| API unreachable | Check Compose health, port, API URL and ADB reverse mapping. |
| Database initialization fails | Check environment values and `docker compose logs db`. Existing volumes retain their initial credentials. |
| Email verification unavailable | Check SMTP settings and API logs. |
| Google sign-in fails | Check client IDs, Android signing fingerprint and authorized web origins. |
| Browser API blocked | Check browser console and backend CORS configuration. |
| Native changes not reflected | Stop the app, run `flutter clean`, `flutter pub get`, then rebuild. |

Stop the backend without deleting data:

```bash
cd backend
docker compose down
```

Do not use `docker compose down -v` unless you intentionally want to delete the development database. Avoid uninstalling HDS or clearing app storage unnecessarily: local data and journal encryption keys may be lost.

## 8. Security and development limitations

- Never commit `backend/.env`, database passwords, SMTP credentials, signing keys or OAuth client secrets. Commit only safe configuration templates.
- Keep the development API bound to loopback. Production deployment requires HTTPS, secure secret management, backups and a separate security review.
- Journal data uses encrypted storage and synchronization payloads. Account recovery may involve server-held recovery key material; do not interpret this as a guarantee of server-blind end-to-end encryption.
- Native Android features and browser behavior differ. Profile customization and other local-only settings should not be assumed to synchronize unless explicitly supported.

## 9. Reflection

Developing HDS helped me understand how MVVM separates presentation state, business logic and persistence, and how Riverpod enables reactive state management and dependency injection. Drift and SQLite support offline functionality, while the Go backend and PostgreSQL extend the system with authenticated synchronization.

Recurring schedules, focus session transitions, native Android services and creative journal gestures introduced challenges involving state consistency, notification timing, autosave and secure storage. Addressing these challenges required debugging, automated testing and full rebuilds when native code changed. The project strengthened my understanding of modular architecture, maintainability and cross-platform development.
