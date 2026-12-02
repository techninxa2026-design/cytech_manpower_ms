# Cytech Manpower Management — connected Android client

The Cytech Manpower Android application is a Flutter client for the **same** workforce system as the ASP.NET Core MVC portal hosted at **https://cytechbd.com/manpower**.

**Integration status:** This branch contains the production client integration and must pass Flutter CI, a connected API smoke test, and physical-device acceptance tests before release. It is NOT safe to assume a debug APK is production ready simply because it builds. See the matching backend pull request in `techninxa2026-design/techninxa_web`.

## GetX production optimization (1.4.0)

The Flutter app keeps the approved Ocean Blue demo layout for every role. `GetMaterialApp` and `WorkforceController` now provide reactive sign-in state, safe role-specific navigation, group search and filters; `WorkforceReactive` updates screens after real CytechBD API changes. The original `AppStore` remains an offline **test fixture** and `ProductionAppStore` is the actual Android startup service.

Added safeguards: coalesced network refresh (no dropped refresh requests), no stale snapshot after sign-out, foreground-only polling, correct Admin-selected requested role in both Users and Accounts creation screens, and accurate production engineer-approval status. The authoritative access-control checks remain on the ASP.NET backend.

Before claiming Play Store readiness, read [the production audit and release checklist](docs/GETX_ROLE_RELEASE_AUDIT.md): release upload key, privacy/Data Safety, account-deletion request paths and real-device Work Permit OCR testing still need completion.

## Architecture

- Central SQL Server records: workers, team/group assignments, chat, notices, complaints, 5-digit Work Permit scans, attendance, individual engineer approvals and gross payroll.
- Android API: `https://cytechbd.com/api/v1/manpower` (HTTPS mandatory). No embedded SQL credentials and no database port published.
- Real worker name/username/password verification by ASP.NET Identity PasswordHasher.
- Each login receives a server-issued revocable bearer token; only a hash is stored on the server, and the device holds the token in encrypted storage (flutter_secure_storage).
- Global **Manpower Admin** is granted/revoked by the corporate site administrator from the web portal, independent from corporate site administrator credentials. Per-group roles: **Supervisor**, **Engineer**, **Member**. The same user may have different group roles. Backend enforces all permissions, not UI buttons.
- Live screens use `ProductionAppStore` plus `ManpowerApi`. The old `AppStore` contains offline seed records only as a **test fixture** for existing widget tests; it is NOT instantiated in `lib/main.dart`.
- Online data refresh on login, successful writes, and periodic polling. Offline server writes are not queued or silently treated as completed; a network failure must display an error.
- System updates use a shared SQL-backed inbox. Manpower Admin can send to all active workers, one group, or selected workers; delivery and read status are shared with the MVC portal through the authenticated API.

## Windows: run the correct Manpower Android app

The **Manpower** Flutter project is `techninxa2026-design/cytech_manpower_ms`, not the separate **IDCOLDA Solar** project. These two apps have different Android application IDs:

- Manpower: `com.techninxa.cytech_mms` using `https://cytechbd.com/api/v1/manpower`.
- IDCOLDA: `com.techninxa.idcolda_ms` using the Solar backend.

To set up the Manpower project on a Windows machine with PowerShell 5.1:

```powershell
cd D:\
if (!(Test-Path 'D:\cytech_manpower_ms\.git')) {
    git clone https://github.com/techninxa2026-design/cytech_manpower_ms.git D:\cytech_manpower_ms
}
cd D:\cytech_manpower_ms
git switch main
git pull --ff-only origin main
git remote -v
.\run-manpower-windows.ps1 -Action Build
```

The script verifies the repository identity, runs `flutter pub get`, Flutter analysis, and widget tests. `-Action Build` creates a debug APK for testing at `build\app\outputs\flutter-apk\app-debug.apk`. For the signed production AAB and APK, configure the company's existing upload key as described below and run `.\run-manpower-windows.ps1 -Action Release`.

For a USB-connected, unlocked Android phone, run `flutter devices` to find its device ID, then:

```powershell
.\run-manpower-windows.ps1 -Action Install -DeviceId YOUR_ANDROID_DEVICE_ID
```

Installation uses `adb install -r` for the **Manpower package only**. It never uninstalls either app, never clears data, and rejects a version downgrade. If Android reports `INSTALL_FAILED_USER_RESTRICTED`, unlock the phone, approve the USB debugging/installation prompts, and check that developer-mode USB installation is permitted by device policy. Do not bypass a device administrator restriction.

If an installed Manpower APK has a different signing certificate or higher version code, stop. Build a properly signed update with a monotonically increasing version code; **do not uninstall the existing app** to get around these checks. The debug APK is for testing, not Play Store distribution.

## Run

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
```

The production API URL is fixed in app source as `https://cytechbd.com/api/v1/manpower`; builds cannot redirect the production app to a different API with a `--dart-define`. A physical Android phone must have internet access and trust the server's HTTPS certificate. Do not disable TLS certificate validation.

The debug APK in GitHub Actions is for testing only. A signed production APK/AAB requires the company's own signing keys and real-device testing. Do not commit keystores, passwords or tokens.

## App/web feature parity

| Area | Android operation | Production web/API behavior |
| --- | --- | --- |
| Login/registration | Password required, no quick-demo access | SQL-backed users, password hash, revocable mobile sessions |
| Manpower Admin | Workers and wage rates, teams, groups, group roles | Globally granted via corporate admin; API 403 for unauthorized writes |
| Group roles | Supervisor / Engineer / Member | Group-scoped authorization checked per request |
| Team/group management | Create/edit teams, group cover image, assignments, archive | SQL transactions/constraints, protected private group image, historical attendance retained |
| Chat/complaints | Chat, engineer complaints, supervisor resolution | SQL events and complaints scoped to assigned groups |
| Work notices | Target users across teams; company, location, time/date | Only chosen recipients, author, and Admin may see |
| Attendance | Work Permit photo required; verify 5-digit printed code | Server reruns OCR, validates photo and submitted code, snapshots wage rates, preserves superseded reports |
| Engineer approval | Independently approves current group attendance | Cannot approve twice or approve own report; revised report requires fresh approval |
| Accounts and daily records | 8h regular plus overtime; admin records and PDF | SQL payroll and print views; evidence access authenticated; wages private |
| Payroll | Estimated gross wages & PDF/share | Historical rate snapshots; not a payslip or payment confirmation |
| System notifications | Shared inbox, unread badge, read receipts; Admin can send to everyone, a group, or selected workers | Recipient-scoped read state shared with the MVC portal; foreground refresh keeps the badge current |

## First real admin

1. Corporate administrator signs in at `https://cytechbd.com/AdminAccess`.
2. Open `https://cytechbd.com/manpower?tab=accounts`.
3. Create a worker with username and a strong **initial password**.
4. In Worker rates & accounts, grant **Manpower administrator access (web and mobile)** to that worker.
5. Use that worker's username and password in both `/manpower/login` and the Android app.

**There is no predefined mobile admin password or demo admin account.** Revoking a worker's Manpower Admin role invalidates their existing mobile sessions; changing a password also revokes active mobile sessions.

## Safety and release sequence

1. Deploy and verify the web API **first**, from its merged reviewed release, using the existing `techninxa_web` Docker Compose project and verified SQL/evidence backups.
2. Test the real APIs against an isolated environment, including authenticated access, 403 checks, OCR on the actual PTW form, supervisor attendance, engineer approvals, monthly totals, and uploads.
3. Install the Android test APK on a physical Android device. Create separate worker accounts and verify that changes made on **web appear in app** and changes made in **app appear on web**. Test over Wi-Fi and mobile data.
4. Verify offline behavior: no approval, wage, notice, or attendance should be reported as saved unless the server confirms it. Verify logout/password reset revoke sessions and that an unassigned worker cannot read permit photographs.
5. Merge, sign and distribute the production Android release only after the end-to-end checks pass.

The old offline prototype does not sync or import stored phone-local demo data. It remains a historical development fixture and is not source-of-truth business data.

Related web backend contract: `MANPOWER-PRODUCTION-API.md` in the MVC repository.
