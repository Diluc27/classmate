# Ateno In-App Updates

Ateno checks for Android APK updates directly against public GitHub Releases
(`https://api.github.com/repos/Diluc27/classmate/releases`) with no API token
or third-party update SDK, and also supports a custom `manifest.json` /
`update.json` asset for local testing or custom hosting.

## Release Channel & Version Policy

1. **Prerelease Channel (Default ON):**
   - Current prerelease builds (such as `v1.0.7-beta.1.<7sha>`) are published
     as GitHub `prerelease: true` releases alongside the APK, `.sha256`, and
     `manifest.json` assets. Draft releases are always ignored.
   - `Settings -> App -> Include prereleases` defaults to `true` so in-app
     update checks discover prereleases out of the box; toggling it off
     restricts checks to non-prerelease releases and clears any stale
     prerelease candidate from Settings. Checks made in a channel that is
     toggled mid-flight are discarded.
2. **Release Parsing:**
   - Selects `ateno-*.apk` first (or any `.apk` asset), reads asset `size` and
     GitHub's `digest` (`sha256:...`), and optionally hydrates an attached
     `update.json` / `manifest.json` asset when present.
   - Optional override `--dart-define=ATENO_UPDATE_MANIFEST_URL=...` accepts
     HTTPS URLs anywhere and plain HTTP only for `localhost`, `127.0.0.1`, and
     `10.0.2.2`.
3. **Version Comparison & Anti-Downgrade Rules:**
   - Never offer or install an update whose explicit `versionCode` is lower
     than the installed Android `versionCode`, or whose SemVer
     `(major, minor, patch)` is lower.
   - Any candidate with higher SemVer (and `versionCode >= installed`) or higher
     explicit `versionCode` is offered.
   - For equal SemVer/implicit build numbers (for example `1.0.0+1` vs
     `v1.0.0-master.<sha>`), optional compile-time `ATENO_BUILD_COMMIT` /
     `ATENO_BUILD_TIME` (or `lastInstalledTag`) compares master builds without
     self-looping on plain local `1.0.0+1` builds.

## Manifest Schema (`update.json` / `manifest.json`)

```json
{
  "versionCode": 2,
  "versionName": "1.0.1",
  "apkUrl": "https://github.com/Diluc27/classmate/releases/download/v1.0.1/ateno-v1.0.1.apk",
  "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
  "sizeBytes": 165180000,
  "mandatory": false,
  "minSupportedVersionCode": 1,
  "releaseNotes": "Bug fixes and improvements."
}
```

## Download, Integrity Verification & Install Flow

1. Downloads to app-private cache (`cacheDir/updates/`) via `.part` temporary
   file with `Range: bytes=...` resume support, explicit cancellation, and
   `403`/`429`/`404`/timeout/truncation handling.
2. Computes SHA-256 over the full downloaded APK and verifies it against the
   GitHub asset `digest` / manifest `sha256`. Any mismatch or incomplete file is
   immediately deleted and never passed to the installer.
3. Calls Android `PackageManager.getPackageArchiveInfo` (`inspectApkArchive`)
   before launching the installer to verify:
   - `packageName == com.ateno.app`
   - `versionCode >= installedVersionCode`
   - Signing certificate SHA-256 matches the currently installed app.
4. Checks `canRequestPackageInstalls()` (`REQUEST_INSTALL_PACKAGES`), directs
   the user to Android Settings (`ACTION_MANAGE_UNKNOWN_APP_SOURCES`) if denied,
   re-checks automatically on app resume, and launches Android's PackageInstaller
   confirmation via `FileProvider` (`${applicationId}.fileprovider`).

## Signing Reality & Release Signing Requirements

- **Current prereleases (`v1.0.0-master.*`)** are debug builds signed with the
  local developer machine's `Android Debug` certificate. An in-place update
  succeeds only when both the installed APK and downloaded APK share that same
  signing certificate; installing across different debug machines or between a
  debug build and a release-signed build (`v1.0.0`) fails signature checks and
  requires uninstalling first (with prior JSON export backup).
- **Production release signing** (`android/app/build.gradle.kts`) expects a
  dedicated release keystore stored outside git, `android/key.properties`
  locally, and CI repository secrets (for example `ANDROID_KEYSTORE_BASE64`,
  `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`) so every release shares
  the same signing certificate. Never commit keystores or secrets.
