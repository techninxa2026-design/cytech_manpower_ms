# Cytech Manpower — GetX, roles and Android release gates

## Production architecture

- UI source of truth: existing Flutter Ocean Blue demo widgets and role-specific screens, retained rather than redesigned into unrelated templates.
- State and navigation: GetX `WorkforceController`, `GetMaterialApp`, role-safe reactive tab selection and `WorkforceReactive` screen adapters. Local form edit controls keep widget-local state to avoid disposing text fields on each server poll.
- Data source: `ProductionAppStore` + `ManpowerApi` over HTTPS to `https://cytechbd.com/api/v1/manpower`. No SQL credentials in Android and no local demo seed used by `main.dart`.
- Authentication: server-issued revocable bearer session stored in encrypted device storage; server determines Admin and group-assignment privileges.
- Synchronization: initial login, authenticated writes, app resume, periodic foreground refresh. Concurrent refreshes are awaited; a successful write isn't falsely reported as unsaved if a later refresh fails. No fake offline success or silent queueing.
- Protected evidence: Work Permit images are server-backed and locally cached only within an authenticated session; cache is removed on logout.

## Original demo role matrix retained

| Role | Available operations | Explicit restrictions |
|---|---|---|
| Admin | Teams, groups, member assignments, chat, notices, attendance reports and approval status, Accounts/payroll, Work Permits, Users & Roles (create, edit, deactivate, delete/archive) | Cannot submit engineer approvals or self-delete; server controls global Admin status |
| Supervisor | Chat assigned groups, publish verified Work Permit attendance with per-worker hours/OT, create work notices, review group complaints | No global Admin Users or payroll; attendance rights granted only in assigned Supervisor groups |
| Engineer | Chat, create group engineering complaints, view work notices, independently approve current attendance in their assigned Engineer groups | Cannot approve their own attendance or another group's records; no Supervisor attendance publishing by Engineer role alone |
| Member | Assigned team/group chat, relevant notices, view records according to existing permissions | No users/payroll/approvals/attendance publish privileges |

One worker can be Supervisor in one group and Engineer in another. Registration and Admin worker creation only request Member/Supervisor/Engineer; effective permissions require Admin group approval.

## Automated release gate

Run from the repository root on a supported Flutter stable SDK:

```powershell
flutter doctor -v
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug --dart-define=CYTECH_MANPOWER_API_BASE=https://cytechbd.com/api/v1/manpower
```

CI executes these checks on pull requests; the debug APK is for QA, **not** Play distribution.

## Signed Google Play bundle

- Application ID: `com.techninxa.cytech_mms` (keep unchanged unless product identity is intentionally migrated).
- Version: `1.4.0+6`. Check Play Console's highest version code and increase the build number if necessary.
- Minimum Android SDK: 24; compile/target SDK: 36 or newer as required by Google Play in late 2026.
- **Never upload a debug-signed APK/AAB.** The release Gradle task requires `android/key.properties` and a private signing keystore. Files are gitignored.

To create a **new** upload key if your company does not already have one, first check whether an existing Play signing upload certificate must be preserved. Do **not** regenerate an existing upload key casually. Use JDK `keytool` on your own Windows computer and back up the keystore offline:

```powershell
cd D:\cytech_manpower_ms
New-Item -ItemType Directory -Force android\keystores | Out-Null
keytool -genkeypair -v -keystore android\keystores\cytech-upload.jks -alias cytech-upload -keyalg RSA -keysize 3072 -validity 10000
Copy-Item android\key.properties.example android\key.properties
# Edit android\key.properties locally; never commit its passwords.
flutter pub get
flutter test
flutter build appbundle --release --dart-define=CYTECH_MANPOWER_API_BASE=https://cytechbd.com/api/v1/manpower
```

The example `storeFile=../keystores/cytech-upload.jks` resolves from `android/app`.

Output: `build/app/outputs/bundle/release/app-release.aab`. Verify the final signature, certificate, app ID, version code, target API, and 16 KB native library compatibility using Play Console/pre-launch checks before rollout.

## Unfinished publication requirements (do not label Play-ready yet)

1. Google Play requires a readily discoverable in-app **account-deletion request** path and a publicly reachable web account-deletion request link because this app offers self-registration. Admin-only user deletion does **not** satisfy a worker's right to request their own deletion. Implement and verify these against the production backend and document any lawful payroll-record retention.
2. Publish and link the actual Cytech Manpower privacy policy in-app and in Play Console; complete the Data Safety form accurately for personal details, work records, and Work Permit images.
3. Test Android Work Permit camera/gallery -> ML Kit OCR -> five-digit confirmation -> attendance upload on real low/high-spec devices. Automated widget tests cannot prove real camera/OCR behavior.
4. Test Admin, Supervisor, Engineer and Member accounts against the **live** CytechBD API, including account revocation mid-session, poor connectivity, approving a corrected attendance record, payroll PDFs, notices and user-management deletion.
5. Confirm release upload key ownership, target API / 16 KB page compatibility, store listing assets, Play App Signing enrollment, and Play pre-launch results.

Do not ship an app claiming full Google Play compliance until every release gate is satisfied.
