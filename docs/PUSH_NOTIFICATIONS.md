# Cytech Manpower Android push notifications

The Android app uses Firebase Cloud Messaging (FCM) for system-tray alerts while the app is in the background or closed, and a local notification for alerts received while the app is open. Tapping an alert opens the existing Notifications inbox. The SQL-backed inbox remains available if push is not configured or a device is offline.

## One-time Firebase setup

1. Create or select the Firebase project for Cytech Manpower and enable Firebase Cloud Messaging.
2. Register an Android app with application ID `com.techninxa.cytech_mms`.
3. Copy `firebase_app_config.example.json` to `firebase_app_config.json` and fill in the Android app's API key, App ID, project ID and sender ID from Firebase project settings.
4. Create a Firebase Admin service-account JSON key for the same project. Keep it private; never add it to Git.
5. Configure the server with the matching project ID and store the service-account file in the persistent app-keys volume at `/var/lib/techninxa/keys/firebase-service-account.json`.

## Android builds

Run these commands from the Flutter repository after creating the local config file:

```bash
flutter pub get
flutter build apk --debug --dart-define-from-file=firebase_app_config.json
```

For a signed release, use the same `--dart-define-from-file=firebase_app_config.json` option with the existing release build command. The upload keystore remains a separate private file. CI intentionally builds without this local config, so its debug APK is not push-configured.

The app asks for notification permission after a successful sign-in, registers the Firebase Installation ID (FID) with the authenticated Manpower API, and removes that account's device registration on logout. Server-generated notices and role-targeted activity events from either the MVC site or Android API are delivered to the stored recipients' app devices. Chat messages remain in the group conversation and do not create duplicate system alerts.

## Device behavior

Push delivery requires Android 7.0+ with Google Play services, network access to FCM, a provisioned Firebase project on both client and server, and the user's notification permission. Android 13+ explicitly asks for notification permission. If the app is force-stopped from Android Settings, Android blocks delivery until the app is opened again. The current repository has an Android target; Huawei devices without Google Play services need a separate Huawei Push Kit integration.

When the Firebase client config is missing, the app still signs in and reads the SQL inbox, but it does not register a push device. When server credentials are missing, the API still accepts device registrations and keeps committed push jobs queued for up to seven days, but phones will not receive OS alerts until the Firebase service account is installed and the app container is restarted.
