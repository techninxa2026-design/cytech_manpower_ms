# Cytech Manpower signed Android release

The Android release is built by GitHub Actions from `main` and published as a GitHub Release asset named `cytech-manpower.apk`. The CI debug APK is never used for public downloads.

## Signing key

Use the same private key that signed any previously distributed direct APK. Do not create a replacement if an existing release key must be preserved. If the app is already distributed through Google Play, verify the Play App Signing certificate before distributing a separate APK; Google-managed app-signing keys cannot be used to sign a matching direct APK. If no production-signed app has ever been distributed, create one dedicated direct-download signing key and keep an offline backup; it becomes the signing identity for future website APK updates.

Create a key only after checking the existing release history:

```bash
mkdir -p "$HOME/.local/share/cytech-signing"
chmod 700 "$HOME/.local/share/cytech-signing"
keytool -genkeypair -v \
  -keystore "$HOME/.local/share/cytech-signing/cytech-upload.jks" \
  -alias cytech-upload \
  -keyalg RSA -keysize 3072 -validity 10000
```

Keep the keystore file and passwords private. Back up the keystore outside this computer. Never commit either the keystore or `android/key.properties`.

## Add the GitHub Actions signing secrets

Run these from Kali after the key is ready and `gh auth status` confirms access to the repository. The commands stream the key and passwords directly into GitHub Secrets; they do not print them.

```bash
repo="techninxa2026-design/cytech_manpower_ms"
keystore="$HOME/.local/share/cytech-signing/cytech-upload.jks"

test -s "$keystore"
gh auth status
base64 -w 0 "$keystore" | gh secret set ANDROID_UPLOAD_KEYSTORE_BASE64 --repo "$repo"

read -r -s -p "Keystore password: " store_password </dev/tty
printf '\n'
printf '%s' "$store_password" | gh secret set ANDROID_KEYSTORE_PASSWORD --repo "$repo"
unset store_password

printf '%s' "cytech-upload" | gh secret set ANDROID_KEY_ALIAS --repo "$repo"

read -r -s -p "Key password: " key_password </dev/tty
printf '\n'
printf '%s' "$key_password" | gh secret set ANDROID_KEY_PASSWORD --repo "$repo"
unset key_password
```

If the alias is different for an existing keystore, use that exact alias. Do not paste any password or key file into chat, an issue, or a repository file.

## Build and publish

The current app version is `1.4.7+13`. After `.github/workflows/android-release.yml` is on `main` and the four secrets are configured, run:

```bash
gh workflow run android-release.yml \
  --repo techninxa2026-design/cytech_manpower_ms \
  --ref main \
  -f release_tag=v1.4.7

gh run list --repo techninxa2026-design/cytech_manpower_ms \
  --workflow android-release.yml --limit 1
```

Wait for the release job to complete successfully. It verifies the APK signature and publishes both `cytech-manpower.apk` and its `cytech-manpower.apk.sha256` checksum. A tag is published only once; bump both the version name and build number in `pubspec.yaml` (for example, `1.4.8+14`) before creating a later release.

## Install that release on the Cytech web host

Run on Kali after the GitHub release is complete. It verifies the GitHub checksum and APK archive, copies the APK to the site's persistent uploads location, then confirms the public download route serves the identical bytes.

```bash
set -euo pipefail

release_tag="v1.4.7"
repo="techninxa2026-design/cytech_manpower_ms"
container="techninxa_web-app-1"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

gh release download "$release_tag" \
  --repo "$repo" \
  --pattern cytech-manpower.apk \
  --pattern cytech-manpower.apk.sha256 \
  --dir "$tmp_dir"

(
  cd "$tmp_dir"
  sha256sum --check cytech-manpower.apk.sha256
)

python3 - "$tmp_dir/cytech-manpower.apk" <<'PY'
import sys
import zipfile

with zipfile.ZipFile(sys.argv[1]) as apk:
    bad_entry = apk.testzip()
    if bad_entry:
        raise SystemExit(f"APK archive is corrupt at {bad_entry}")
print("APK archive is valid")
PY

sudo docker inspect "$container" >/dev/null
sudo docker cp "$tmp_dir/cytech-manpower.apk" \
  "$container:/app/wwwroot/uploads/cytech-manpower.apk"
sudo docker exec -u 0 "$container" \
  chmod 0644 /app/wwwroot/uploads/cytech-manpower.apk

curl -fsSL --retry 5 --retry-connrefused \
  https://cytechbd.com/download-app \
  -o "$tmp_dir/live.apk"
cmp "$tmp_dir/cytech-manpower.apk" "$tmp_dir/live.apk"
printf 'Live APK verified: https://cytechbd.com/download-app\n'
```

The final byte-for-byte check must pass before treating the public download as updated. If it fails, do not distribute the link; inspect the MVC download route and container volume path.
