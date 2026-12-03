# Cytech Manpower Android push notifications

The Android app uses Firebase Cloud Messaging (FCM) for system-tray alerts while the app is in the background or closed, and a local notification for alerts received while the app is open. Tapping an alert opens the existing Notifications inbox. The SQL-backed inbox remains available if a device is offline.

## Android Firebase client setup

The Firebase Android app is registered for package `com.techninxa.cytech_mms`. Its client configuration is stored in `android/app/google-services.json` and processed by the Google Services Gradle plugin. The matching Dart options are in `lib/firebase_options.dart`; `PushNotificationService` initializes Firebase with those options. No local `firebase_app_config.json` or `--dart-define` values are needed.

This config contains app-side identifiers and an API key that are public client configuration, not an Admin SDK credential. Keep the Admin service-account JSON and Android release signing keystore private.

The Android dependencies are FlutterFire packages already listed in `pubspec.yaml`. Do not add the native Firebase BoM or Analytics unless the app starts using those native products separately.

## Server push credentials

Push delivery also requires a Firebase Admin service-account JSON for the same Firebase project. Keep it private and install it on the web/API host at the persistent app-keys location:

```text
/var/lib/techninxa/keys/firebase-service-account.json
```

The backend project ID and service-account project must match the Android client project. Restart the app container after changing server credentials. Never put this Admin credential in the Android app or GitHub.

## Build the Android app

From the Flutter repository root:

```powershell
flutter pub get
flutter run
```

For a signed release APK, configure the existing private release key locally in `android/key.properties`, then run:

```powershell
flutter build apk --release
```

The release signing key is not included in the repository. Use the same key used by any previous production release.

## Device behavior

The app requests notification permission after a successful sign-in, registers the Firebase Installation ID (FID) with the authenticated Manpower API, and removes that account's device registration on logout. Server-generated notices and role-targeted activity events are sent to the stored recipients' devices. Chat messages remain in the group conversation and do not create duplicate system alerts.

Android push delivery requires network access to FCM, Google Play services on the device, a provisioned Firebase project on both client and server, and the user's notification permission. Android 13+ explicitly asks for notification permission. If the app is force-stopped from Android Settings, Android blocks delivery until the app is opened again. Huawei devices without Google Play services need a separate Huawei Push Kit integration.
