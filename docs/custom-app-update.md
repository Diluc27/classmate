# Custom in-app updates

Ateno uses a small self-hosted update flow for Android release APKs. No
third-party update service is involved: the app fetches a JSON manifest from
`ATENO_UPDATE_MANIFEST_URL`, compares `versionCode` with the installed APK,
downloads the APK, verifies its SHA-256 and hands it to the Android package
installer through a `FileProvider`.

Update checks are **disabled by default**. Normal builds make no update network
calls unless the manifest URL is supplied at build time.

## Manifest format

```json
{
  "versionCode": 2,
  "versionName": "1.0.1",
  "apkUrl": "https://downloads.example.com/ateno-1.0.1.apk",
  "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
  "mandatory": false,
  "minSupportedVersionCode": 1,
  "releaseNotes": "Bug fixes and speed-ups."
}
```

| Field | Required | Rules |
| --- | --- | --- |
| `versionCode` | yes | Positive integer; must be greater than the installed version to trigger an update. |
| `versionName` | yes | Non-empty display version string. |
| `apkUrl` | yes | Absolute URL. HTTPS is required; plain HTTP is accepted only for `localhost`, `127.0.0.1` and `10.0.2.2` (emulator host loopback). |
| `sha256` | yes | Exactly 64 hexadecimal characters (case-insensitive); the downloaded APK must match before install. |
| `mandatory` | no | Boolean, default `false`. `true` forces the update dialog with no dismiss option. |
| `minSupportedVersionCode` | no | Positive integer. Installed versions below this value get a mandatory update. |
| `releaseNotes` | no | String shown in the dialog when non-empty. |

Decision rules:

1. `manifest.versionCode <= installedVersionCode` -> no update (downgrades are
   also refused during download).
2. `mandatory == true` or `installedVersionCode < minSupportedVersionCode` ->
   mandatory update (cannot be dismissed).
3. Otherwise -> optional update (shown on every app open unless **Later** was
   chosen for that `versionCode`; tapping outside dismisses only for the
   current open, and a newer `versionCode` prompts again).

The manifest URL itself follows the same HTTPS/local-HTTP rule.

## Building with updates enabled

```powershell
flutter build apk --release `
  --dart-define=ATENO_UPDATE_MANIFEST_URL=https://downloads.example.com/manifest.json
```

Without `--dart-define=ATENO_UPDATE_MANIFEST_URL=...`, the update host is a
pass-through and performs no fetch.

## Release steps

1. Bump `version` in `pubspec.yaml` (for example `1.0.0+1` -> `1.0.1+2`). The
   `+N` value becomes the Android `versionCode`.
2. Build the signed release APK with the manifest URL dart-define. Always sign
   with the same keystore as previous releases; Android rejects updates signed
   with a different key.
3. Compute the APK SHA-256:

   ```powershell
   (Get-FileHash -Algorithm SHA256 .\build\app\outputs\flutter-apk\app-release.apk).Hash.ToLower()
   ```

4. Upload the APK and publish `manifest.json` with the new `versionCode`,
   `versionName`, `apkUrl`, lowercase `sha256`, `mandatory` /
   `minSupportedVersionCode` as needed, and `releaseNotes`.
5. Verify the manifest URL serves HTTPS with a valid certificate and that the
   APK URL is reachable from devices.

## Android pieces

- `AndroidManifest.xml`: `INTERNET`, `REQUEST_INSTALL_PACKAGES`, and the
  `androidx.core.content.FileProvider` provider (`${applicationId}.fileprovider`).
- `android/app/src/main/res/xml/file_paths.xml`: exposes `cacheDir/updates/`.
- `MainActivity.kt`: `com.ateno.app/app_update` MethodChannel methods:
  - `getInstalledVersionCode`
  - `getDownloadDirectory`
  - `canRequestPackageInstalls`
  - `openInstallPermissionSettings`
  - `installApk` (`{ "path": "<apk path>" }` -> `installLaunched` or
    `permissionRequired`)

Downloaded APKs are stored in the app cache (`cacheDir/updates/`) as
`ateno-<versionCode>.apk` and deleted if SHA-256 verification fails.

## Emulator test plan (local manifest + APK server)

1. Bump the app version in the test build (for example to `+2`), build and
   install that APK on the emulator first, or build the current `+1` APK and
   publish a manifest with `versionCode: 2`.
2. Create a temporary folder with `manifest.json` and the release APK, for
   example `ateno-2.apk`. Set `apkUrl` to
   `http://10.0.2.2:8000/ateno-2.apk` (the emulator reaches the host
   machine at `10.0.2.2`) and put the real lowercase APK SHA-256 in `sha256`.
3. Serve the folder on the host:

   ```powershell
   python -m http.server 8000 --bind 0.0.0.0
   ```

4. Build and install the app pointed at the local manifest:

   ```powershell
   flutter run -d emulator-5554 `
     --dart-define=ATENO_UPDATE_MANIFEST_URL=http://10.0.2.2:8000/manifest.json
   ```

5. Verify on the emulator:
   - **Optional**: manifest `mandatory: false` and `minSupportedVersionCode: 1`
     -> dialog shows version and notes; **Later** and outside tap dismiss it;
     **Update now** downloads with progress, verifies, asks for unknown-sources
     permission the first time (**Open settings** -> allow -> **Try again**),
     then opens the system installer.
   - **Mandatory**: `mandatory: true` or `minSupportedVersionCode` above the
     installed version -> dialog has no **Later** and cannot be dismissed.
   - **No update**: manifest `versionCode` equal to or lower than installed ->
     no dialog.
   - **Bad hash**: change one character in `sha256` -> download fails with a
     SHA-256 error, the partial/APK file is removed, and **Retry** is offered.
   - **Disabled build**: build without the dart-define -> no dialog and no
     update request in logs.
