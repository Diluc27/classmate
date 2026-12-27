import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/constants.dart';

typedef AppUpdateFetcher = Future<String> Function(Uri uri);
typedef AppUpdateProgress = void Function(int receivedBytes, int? totalBytes);
typedef AppUpdateClock = DateTime Function();

/// Cancellation token for an in-flight APK download.
class AppUpdateCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final void Function() listener in List<void Function()>.from(
      _listeners,
    )) {
      listener();
    }
    _listeners.clear();
  }

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }
}

class AppUpdateCancelledException implements Exception {
  const AppUpdateCancelledException();
}

/// Chunked APK stream request supporting HTTP Range resume and cancellation.
typedef AppUpdateByteFetcher =
    Future<AppUpdateDownloadStream> Function(
      Uri uri, {
      int resumeFromBytes,
      AppUpdateCancelToken? cancelToken,
    });

class AppUpdateDownloadStream {
  const AppUpdateDownloadStream({
    required this.stream,
    required this.isResumed,
    this.totalBytes,
  });

  final Stream<List<int>> stream;
  final bool isResumed;
  final int? totalBytes;
}

enum AppUpdateDecision { none, optional, mandatory }

enum AppUpdateInstallResult { installLaunched, permissionRequired }

class AppUpdateException implements Exception {
  const AppUpdateException(this.message);

  final String message;

  @override
  String toString() => 'AppUpdateException: $message';
}

const String defaultGitHubReleasesUrl =
    'https://api.github.com/repos/Diluc27/classmate/releases';

const Set<String> _localUpdateHosts = <String>{
  'localhost',
  '127.0.0.1',
  '10.0.2.2',
};

/// Update URLs must use HTTPS. Plain HTTP is only accepted for local
/// development or test servers reachable from the host or Android emulator.
bool isAllowedAppUpdateUri(Uri uri) {
  if (!uri.isAbsolute || uri.host.isEmpty) return false;
  if (uri.scheme == 'https') return true;
  if (uri.scheme != 'http') return false;
  return _localUpdateHosts.contains(uri.host.toLowerCase());
}

/// Semantic version + optional `-prerelease` (`-master.<sha>`) + `+build` parser.
class AppVersion {
  const AppVersion({
    required this.major,
    required this.minor,
    required this.patch,
    required this.raw,
    this.prerelease,
    this.masterCommit,
    this.buildNumber,
  });

  final int major;
  final int minor;
  final int patch;
  final String raw;
  final String? prerelease;
  final String? masterCommit;
  final int? buildNumber;

  bool get isPrerelease => prerelease != null && prerelease!.isNotEmpty;

  static final RegExp _pattern = RegExp(
    r'^[vV]?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+(\d+))?$',
  );

  static AppVersion? tryParse(String input) {
    final String trimmed = input.trim();
    final RegExpMatch? match = _pattern.firstMatch(trimmed);
    if (match == null) return null;
    final String? pre = match.group(4);
    String? commit;
    if (pre != null) {
      final RegExpMatch? masterMatch = RegExp(
        r'^master\.([0-9a-fA-F]{7,40})$',
      ).firstMatch(pre);
      if (masterMatch != null) {
        commit = masterMatch.group(1)!.toLowerCase();
      }
    }
    return AppVersion(
      major: int.parse(match.group(1)!),
      minor: int.parse(match.group(2)!),
      patch: int.parse(match.group(3)!),
      raw: trimmed,
      prerelease: pre,
      masterCommit: commit,
      buildNumber: match.group(5) != null ? int.parse(match.group(5)!) : null,
    );
  }

  int compareBaseSemver(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }
}

bool isSameCommitSha(String? a, String? b) {
  if (a == null || b == null) return false;
  final String left = a.trim().toLowerCase();
  final String right = b.trim().toLowerCase();
  if (left.length < 7 || right.length < 7) return false;
  return left.startsWith(right) || right.startsWith(left);
}

/// Metadata for the currently installed Ateno binary.
class InstalledAppInfo {
  const InstalledAppInfo({
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    this.signingCertSha256,
    this.buildCommit,
    this.buildTime,
    this.lastInstalledTag,
  });

  final String packageName;
  final String versionName;
  final int versionCode;
  final String? signingCertSha256;
  final String? buildCommit;
  final DateTime? buildTime;
  final String? lastInstalledTag;

  InstalledAppInfo copyWith({
    String? buildCommit,
    DateTime? buildTime,
    String? lastInstalledTag,
  }) {
    return InstalledAppInfo(
      packageName: packageName,
      versionName: versionName,
      versionCode: versionCode,
      signingCertSha256: signingCertSha256,
      buildCommit: buildCommit ?? this.buildCommit,
      buildTime: buildTime ?? this.buildTime,
      lastInstalledTag: lastInstalledTag ?? this.lastInstalledTag,
    );
  }
}

/// Parsed APK archive metadata read via Android `PackageManager`.
class ApkArchiveInfo {
  const ApkArchiveInfo({
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    this.signingCertSha256,
  });

  final String packageName;
  final String versionName;
  final int versionCode;
  final String? signingCertSha256;
}

/// Custom JSON manifest or normalized GitHub release update descriptor.
///
/// Manifest JSON fields: `versionCode`, `versionName`, `apkUrl`, `sha256`,
/// optional `mandatory`, `minSupportedVersionCode`, `releaseNotes`, `tagName`,
/// `sizeBytes`, `prerelease`, `publishedAt`.
class AppUpdateManifest {
  const AppUpdateManifest({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    required this.sha256,
    this.mandatory = false,
    this.minSupportedVersionCode,
    this.releaseNotes,
    this.tagName,
    this.sizeBytes,
    this.prerelease = false,
    this.publishedAt,
    this.manifestAssetUrl,
    this.hasExplicitVersionCode = true,
  });

  factory AppUpdateManifest.fromJson(Map<String, dynamic> json) {
    final int versionCode = _requireInt(json, 'versionCode');
    if (versionCode <= 0) {
      throw const AppUpdateException('Manifest versionCode must be positive.');
    }
    final String versionName = _requireString(json, 'versionName');
    final String apkUrl = _requireString(json, 'apkUrl');
    final Uri? parsedApkUrl = Uri.tryParse(apkUrl);
    if (parsedApkUrl == null || !isAllowedAppUpdateUri(parsedApkUrl)) {
      throw const AppUpdateException(
        'Manifest apkUrl must be an HTTPS URL (HTTP is allowed only for '
        'localhost, 127.0.0.1 or 10.0.2.2).',
      );
    }
    final String digest = normalizeSha256(_requireString(json, 'sha256'));
    final Object? rawMandatory = json['mandatory'];
    if (rawMandatory != null && rawMandatory is! bool) {
      throw const AppUpdateException('Manifest mandatory must be a boolean.');
    }
    final int? minSupportedVersionCode = _optionalPositiveInt(
      json,
      'minSupportedVersionCode',
    );
    final int? sizeBytes = _optionalPositiveInt(json, 'sizeBytes');
    final Object? rawNotes = json['releaseNotes'];
    if (rawNotes != null && rawNotes is! String) {
      throw const AppUpdateException('Manifest releaseNotes must be a string.');
    }
    final String? releaseNotes =
        rawNotes is String && rawNotes.trim().isNotEmpty
        ? rawNotes.trim()
        : null;
    final Object? rawTag = json['tagName'];
    final String? tagName = rawTag is String && rawTag.trim().isNotEmpty
        ? rawTag.trim()
        : null;
    final Object? rawPublishedAt = json['publishedAt'];
    final DateTime? publishedAt = rawPublishedAt is String
        ? DateTime.tryParse(rawPublishedAt)?.toUtc()
        : null;
    return AppUpdateManifest(
      versionCode: versionCode,
      versionName: versionName,
      apkUrl: parsedApkUrl,
      sha256: digest,
      mandatory: rawMandatory is bool ? rawMandatory : false,
      minSupportedVersionCode: minSupportedVersionCode,
      releaseNotes: releaseNotes,
      tagName: tagName,
      sizeBytes: sizeBytes,
      prerelease: json['prerelease'] == true,
      publishedAt: publishedAt,
      hasExplicitVersionCode: true,
    );
  }

  final int versionCode;
  final String versionName;
  final Uri apkUrl;
  final String sha256;
  final bool mandatory;
  final int? minSupportedVersionCode;
  final String? releaseNotes;
  final String? tagName;
  final int? sizeBytes;
  final bool prerelease;
  final DateTime? publishedAt;
  final Uri? manifestAssetUrl;
  final bool hasExplicitVersionCode;

  String get displayVersion =>
      tagName ??
      (hasExplicitVersionCode
          ? 'v$versionName (build $versionCode)'
          : 'v$versionName');

  /// User-facing semantic version string stripped of prerelease/commit suffixes.
  String get cleanVersionName {
    final AppVersion? parsed =
        AppVersion.tryParse(versionName) ??
        (tagName != null ? AppVersion.tryParse(tagName!) : null);
    if (parsed != null) {
      return '${parsed.major}.${parsed.minor}.${parsed.patch}';
    }
    return versionName.replaceFirst(RegExp(r'^[vV]'), '');
  }

  AppUpdateManifest mergeManifestAsset(AppUpdateManifest manifestAsset) {
    return AppUpdateManifest(
      versionCode: manifestAsset.versionCode,
      versionName: manifestAsset.versionName,
      apkUrl: manifestAsset.apkUrl,
      sha256: manifestAsset.sha256,
      mandatory: manifestAsset.mandatory || mandatory,
      minSupportedVersionCode:
          manifestAsset.minSupportedVersionCode ?? minSupportedVersionCode,
      releaseNotes: manifestAsset.releaseNotes ?? releaseNotes,
      tagName: tagName ?? manifestAsset.tagName,
      sizeBytes: manifestAsset.sizeBytes ?? sizeBytes,
      prerelease: prerelease,
      publishedAt: publishedAt ?? manifestAsset.publishedAt,
      hasExplicitVersionCode: true,
    );
  }
}

/// Normalizes a SHA-256 string (accepting `sha256:<hex>` or bare `<hex>`).
String normalizeSha256(String raw) {
  String trimmed = raw.trim();
  if (trimmed.toLowerCase().startsWith('sha256:')) {
    trimmed = trimmed.substring('sha256:'.length).trim();
  }
  final String normalized = trimmed.toLowerCase();
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(normalized)) {
    throw const AppUpdateException(
      'Release sha256 digest must be 64 hexadecimal characters.',
    );
  }
  return normalized;
}

int _requireInt(Map<String, dynamic> json, String field) {
  final Object? value = json[field];
  if (value is! int) {
    throw AppUpdateException('Manifest $field must be an integer.');
  }
  return value;
}

int? _optionalPositiveInt(Map<String, dynamic> json, String field) {
  final Object? value = json[field];
  if (value == null) return null;
  if (value is! int || value <= 0) {
    throw AppUpdateException('Manifest $field must be a positive integer.');
  }
  return value;
}

String _requireString(Map<String, dynamic> json, String field) {
  final Object? value = json[field];
  if (value is! String || value.trim().isEmpty) {
    throw AppUpdateException('Manifest $field must be a non-empty string.');
  }
  return value.trim();
}

AppUpdateManifest parseAppUpdateManifest(String source) {
  late final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    throw const AppUpdateException('Update manifest is not valid JSON.');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const AppUpdateException('Update manifest must be a JSON object.');
  }
  return AppUpdateManifest.fromJson(decoded);
}

/// Parses a GitHub release object into an [AppUpdateManifest], returning `null`
/// for drafts, filtered prereleases, or releases without an `.apk` asset.
AppUpdateManifest? parseGitHubReleaseJson(
  Map<String, dynamic> release, {
  required bool includePrereleases,
}) {
  if (release['draft'] == true) return null;
  final bool prerelease = release['prerelease'] == true;
  if (prerelease && !includePrereleases) return null;

  final Object? rawTag = release['tag_name'];
  if (rawTag is! String || rawTag.trim().isEmpty) return null;
  final String tagName = rawTag.trim();
  final AppVersion? parsedTag = AppVersion.tryParse(tagName);
  final String versionName = parsedTag != null
      ? (parsedTag.prerelease != null
            ? '${parsedTag.major}.${parsedTag.minor}.${parsedTag.patch}-${parsedTag.prerelease}'
            : '${parsedTag.major}.${parsedTag.minor}.${parsedTag.patch}')
      : (tagName.startsWith('v') || tagName.startsWith('V')
            ? tagName.substring(1)
            : tagName);
  final int versionCode = parsedTag?.buildNumber ?? 1;

  final Object? rawAssets = release['assets'];
  if (rawAssets is! List<Object?>) return null;
  final List<Map<String, dynamic>> assets = rawAssets
      .whereType<Map<String, dynamic>>()
      .toList();

  Map<String, dynamic>? apkAsset;
  for (final Map<String, dynamic> asset in assets) {
    final String name = (asset['name'] as String? ?? '').toLowerCase();
    if (name.startsWith('ateno-') && name.endsWith('.apk')) {
      apkAsset = asset;
      break;
    }
  }
  apkAsset ??= assets.cast<Map<String, dynamic>?>().firstWhere((asset) {
    final String name = (asset?['name'] as String? ?? '').toLowerCase();
    return name.endsWith('.apk');
  }, orElse: () => null);
  if (apkAsset == null) return null;

  final String? downloadUrlRaw = apkAsset['browser_download_url'] as String?;
  final Uri? apkUrl = downloadUrlRaw != null
      ? Uri.tryParse(downloadUrlRaw)
      : null;
  if (apkUrl == null || !isAllowedAppUpdateUri(apkUrl)) return null;

  Uri? manifestAssetUrl;
  for (final Map<String, dynamic> asset in assets) {
    final String name = (asset['name'] as String? ?? '').toLowerCase();
    if (name == 'update.json' || name == 'manifest.json') {
      final String? urlStr = asset['browser_download_url'] as String?;
      final Uri? parsed = urlStr != null ? Uri.tryParse(urlStr) : null;
      if (parsed != null && isAllowedAppUpdateUri(parsed)) {
        manifestAssetUrl = parsed;
        break;
      }
    }
  }

  final String? rawDigest = apkAsset['digest'] as String?;
  String sha256Hex = '';
  if (rawDigest != null && rawDigest.trim().isNotEmpty) {
    sha256Hex = normalizeSha256(rawDigest);
  }
  final int? sizeBytes =
      apkAsset['size'] is int && (apkAsset['size'] as int) > 0
      ? apkAsset['size'] as int
      : null;
  final String? rawBody = release['body'] as String?;
  final String? releaseNotes = rawBody != null && rawBody.trim().isNotEmpty
      ? rawBody.trim()
      : null;
  final String? rawPublished = release['published_at'] as String?;
  final DateTime? publishedAt = rawPublished != null
      ? DateTime.tryParse(rawPublished)?.toUtc()
      : null;

  return AppUpdateManifest(
    versionCode: versionCode,
    versionName: versionName,
    apkUrl: apkUrl,
    sha256: sha256Hex,
    mandatory: false,
    releaseNotes: releaseNotes,
    tagName: tagName,
    sizeBytes: sizeBytes,
    prerelease: prerelease,
    publishedAt: publishedAt,
    manifestAssetUrl: manifestAssetUrl,
    hasExplicitVersionCode: parsedTag?.buildNumber != null,
  );
}

/// Parses either a custom manifest object, a single GitHub release object, or
/// a GitHub `/releases` JSON array.
List<AppUpdateManifest> parseUpdateReleasesPayload(
  String source, {
  required bool includePrereleases,
}) {
  late final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    throw const AppUpdateException('Update response is not valid JSON.');
  }

  if (decoded is List<Object?>) {
    final List<AppUpdateManifest> candidates = <AppUpdateManifest>[];
    for (final Object? entry in decoded) {
      if (entry is Map<String, dynamic>) {
        final AppUpdateManifest? parsed = parseGitHubReleaseJson(
          entry,
          includePrereleases: includePrereleases,
        );
        if (parsed != null) candidates.add(parsed);
      }
    }
    return candidates;
  }

  if (decoded is Map<String, dynamic>) {
    if (decoded.containsKey('tag_name') && decoded.containsKey('assets')) {
      final AppUpdateManifest? single = parseGitHubReleaseJson(
        decoded,
        includePrereleases: includePrereleases,
      );
      return single != null
          ? <AppUpdateManifest>[single]
          : <AppUpdateManifest>[];
    }
    return <AppUpdateManifest>[AppUpdateManifest.fromJson(decoded)];
  }

  throw const AppUpdateException(
    'Update response must be a JSON object or array.',
  );
}

/// Version comparison policy:
///
/// 1. Never downgrade an explicit [versionCode] (`candidate.versionCode < installed.versionCode`).
/// 2. Compare SemVer `(major, minor, patch)`: higher offers update; lower refuses.
/// 3. For equal SemVer, an explicit higher `versionCode` offers update.
/// 4. For equal SemVer and equal/implicit `versionCode` (`1.0.0+1` vs
///    `v1.0.0-master.<sha>`):
///    - Matching `lastInstalledTag` or matching `buildCommit` is up to date.
///    - If installed build carries `buildCommit` or `buildTime` (or an installed
///      master prerelease is older than a newer master release `publishedAt`),
///      a newer master build is offered.
///    - A plain build without commit/build-time metadata does not self-loop on
///      same-version `-master.<sha>` prereleases.
bool isUpdateCandidateNewer({
  required InstalledAppInfo installed,
  required AppUpdateManifest candidate,
}) {
  if (candidate.hasExplicitVersionCode &&
      candidate.versionCode < installed.versionCode) {
    return false;
  }

  final AppVersion? installedVer = AppVersion.tryParse(installed.versionName);
  final AppVersion? candidateVer = AppVersion.tryParse(
    candidate.tagName ?? candidate.versionName,
  );

  if (installedVer != null && candidateVer != null) {
    final int semverCmp = candidateVer.compareBaseSemver(installedVer);
    if (semverCmp < 0) return false;
    if (semverCmp > 0) {
      if (candidate.hasExplicitVersionCode &&
          candidate.versionCode < installed.versionCode) {
        return false;
      }
      return true;
    }
  }

  if (candidate.hasExplicitVersionCode &&
      candidate.versionCode > installed.versionCode) {
    return true;
  }

  if (candidate.tagName != null &&
      installed.lastInstalledTag != null &&
      candidate.tagName == installed.lastInstalledTag) {
    return false;
  }

  final bool candidateIsMaster = candidateVer?.masterCommit != null;
  final bool installedIsMaster =
      (installedVer?.isPrerelease ?? false) ||
      (installed.buildCommit != null && installed.buildCommit!.isNotEmpty);

  if (candidateIsMaster) {
    if (installed.buildCommit != null &&
        installed.buildCommit!.isNotEmpty &&
        isSameCommitSha(candidateVer!.masterCommit, installed.buildCommit)) {
      return false;
    }
    if (installed.buildTime != null && candidate.publishedAt != null) {
      return candidate.publishedAt!.isAfter(installed.buildTime!);
    }
    return installed.buildCommit != null && installed.buildCommit!.isNotEmpty;
  }

  if (candidateVer != null && candidateVer.isPrerelease) {
    return false;
  }

  // Non-prerelease tag with same base SemVer (e.g. legacy v1.0.0 vs 1.0.0+1):
  // supersede an installed prerelease only if it wasn't published earlier than
  // the installed build.
  if (installedIsMaster) {
    if (installed.buildTime != null && candidate.publishedAt != null) {
      return candidate.publishedAt!.isAfter(installed.buildTime!);
    }
    return false;
  }

  return false;
}

int compareManifestPreference(AppUpdateManifest a, AppUpdateManifest b) {
  if (a.hasExplicitVersionCode || b.hasExplicitVersionCode) {
    final int codeCmp = b.versionCode.compareTo(a.versionCode);
    if (codeCmp != 0) return codeCmp;
  }
  final AppVersion? va = AppVersion.tryParse(a.tagName ?? a.versionName);
  final AppVersion? vb = AppVersion.tryParse(b.tagName ?? b.versionName);
  if (va != null && vb != null) {
    final int semCmp = vb.compareBaseSemver(va);
    if (semCmp != 0) return semCmp;
  }
  final DateTime? pa = a.publishedAt;
  final DateTime? pb = b.publishedAt;
  if (pa != null && pb != null) {
    final int timeCmp = pb.compareTo(pa);
    if (timeCmp != 0) return timeCmp;
  }
  return (b.prerelease ? 1 : 0).compareTo(a.prerelease ? 1 : 0);
}

AppUpdateDecision decideAppUpdate({
  required int installedVersionCode,
  required AppUpdateManifest manifest,
  InstalledAppInfo? installedInfo,
}) {
  final InstalledAppInfo installed =
      installedInfo ??
      InstalledAppInfo(
        packageName: 'com.ateno.app',
        versionName: '1.0.0',
        versionCode: installedVersionCode,
      );
  if (!isUpdateCandidateNewer(installed: installed, candidate: manifest)) {
    return AppUpdateDecision.none;
  }
  final int? minSupported = manifest.minSupportedVersionCode;
  if (manifest.mandatory ||
      (minSupported != null && installed.versionCode < minSupported)) {
    return AppUpdateDecision.mandatory;
  }
  return AppUpdateDecision.optional;
}

const String _manifestUrlDefine = String.fromEnvironment(
  'ATENO_UPDATE_MANIFEST_URL',
);
const String _buildCommitDefine = String.fromEnvironment('ATENO_BUILD_COMMIT');
const String _buildTimeDefine = String.fromEnvironment('ATENO_BUILD_TIME');

/// Update endpoint configuration. Defaults to the public GitHub Releases API
/// for `Diluc27/classmate`, with an optional `--dart-define=ATENO_UPDATE_MANIFEST_URL=...`
/// override for custom/local testing.
class AppUpdateConfig {
  AppUpdateConfig({
    Uri? endpointUrl,
    this.isCustomEndpoint = false,
    this.buildCommit,
    this.buildTime,
  }) : endpointUrl = endpointUrl ?? Uri.parse(defaultGitHubReleasesUrl);

  final Uri endpointUrl;
  final bool isCustomEndpoint;
  final String? buildCommit;
  final DateTime? buildTime;

  Uri? get manifestUrl => endpointUrl;
  bool get enabled => true;

  factory AppUpdateConfig.fromEnvironment({Map<String, String>? values}) {
    final Map<String, String> overrides = values ?? const <String, String>{};
    final String rawUrl =
        (overrides['ATENO_UPDATE_MANIFEST_URL'] ?? _manifestUrlDefine).trim();
    final Uri uri;
    final bool isCustom;
    if (rawUrl.isEmpty) {
      uri = Uri.parse(defaultGitHubReleasesUrl);
      isCustom = false;
    } else {
      final Uri? parsed = Uri.tryParse(rawUrl);
      if (parsed == null || !isAllowedAppUpdateUri(parsed)) {
        throw const AppUpdateException(
          'ATENO_UPDATE_MANIFEST_URL must be an HTTPS URL (HTTP is allowed '
          'only for localhost, 127.0.0.1 or 10.0.2.2).',
        );
      }
      uri = parsed;
      isCustom = true;
    }

    final String rawCommit =
        (overrides['ATENO_BUILD_COMMIT'] ?? _buildCommitDefine).trim();
    final String rawTime = (overrides['ATENO_BUILD_TIME'] ?? _buildTimeDefine)
        .trim();

    return AppUpdateConfig(
      endpointUrl: uri,
      isCustomEndpoint: isCustom,
      buildCommit: rawCommit.isNotEmpty ? rawCommit.toLowerCase() : null,
      buildTime: rawTime.isNotEmpty
          ? DateTime.tryParse(rawTime)?.toUtc()
          : null,
    );
  }
}

enum BackgroundDownloadStatus {
  idle,
  downloading,
  verifying,
  completed,
  cancelled,
  error;

  static BackgroundDownloadStatus fromWire(String? raw) {
    return switch (raw) {
      'downloading' => BackgroundDownloadStatus.downloading,
      'verifying' => BackgroundDownloadStatus.verifying,
      'completed' => BackgroundDownloadStatus.completed,
      'cancelled' => BackgroundDownloadStatus.cancelled,
      'error' => BackgroundDownloadStatus.error,
      _ => BackgroundDownloadStatus.idle,
    };
  }
}

class BackgroundDownloadState {
  const BackgroundDownloadState({
    required this.status,
    this.url,
    this.destinationPath,
    this.expectedSha256,
    this.displayVersion,
    this.tagName,
    this.receivedBytes = 0,
    this.totalBytes,
    this.errorMessage,
    this.updatedAtMs = 0,
  });

  factory BackgroundDownloadState.fromMap(Map<Object?, Object?> raw) {
    final Object? totalRaw = raw['totalBytes'];
    final int? total = totalRaw is int && totalRaw > 0 ? totalRaw : null;
    final Object? receivedRaw = raw['receivedBytes'];
    final int received = receivedRaw is int && receivedRaw >= 0
        ? receivedRaw
        : 0;
    final Object? updatedRaw = raw['updatedAtMs'];
    return BackgroundDownloadState(
      status: BackgroundDownloadStatus.fromWire(raw['status'] as String?),
      url: raw['url'] as String?,
      destinationPath: raw['destinationPath'] as String?,
      expectedSha256: (raw['expectedSha256'] as String?)?.toLowerCase(),
      displayVersion: raw['displayVersion'] as String?,
      tagName: raw['tagName'] as String?,
      receivedBytes: received,
      totalBytes: total,
      errorMessage: raw['errorMessage'] as String?,
      updatedAtMs: updatedRaw is int ? updatedRaw : 0,
    );
  }

  final BackgroundDownloadStatus status;
  final String? url;
  final String? destinationPath;
  final String? expectedSha256;
  final String? displayVersion;
  final String? tagName;
  final int receivedBytes;
  final int? totalBytes;
  final String? errorMessage;
  final int updatedAtMs;
}

/// Native Android capabilities needed by the in-app updater.
abstract class AppUpdatePlatform {
  const AppUpdatePlatform();

  bool get supportsBackgroundDownload => false;

  Future<int> installedVersionCode();
  Future<InstalledAppInfo> installedAppInfo();
  Future<ApkArchiveInfo?> inspectApkArchive(File apk);
  Future<String> downloadDirectoryPath();
  Future<bool> canRequestPackageInstalls();
  Future<void> openInstallPermissionSettings();
  Future<AppUpdateInstallResult> installApk(File apk);

  void setBackgroundListeners({
    void Function(BackgroundDownloadState state)? onStateChanged,
    VoidCallback? onOpenUpdateRequested,
  }) {}

  Future<BackgroundDownloadState?> startBackgroundDownload({
    required Uri url,
    required String destinationPath,
    required String expectedSha256,
    required String displayVersion,
    String? tagName,
    int? sizeBytes,
  }) async => null;

  Future<void> cancelBackgroundDownload() async {}

  Future<BackgroundDownloadState?> getBackgroundDownloadStatus() async => null;

  Future<void> clearBackgroundDownloadStatus() async {}
}

/// MethodChannel bridge implemented in `MainActivity.kt`.
class AndroidAppUpdatePlatform extends AppUpdatePlatform {
  const AndroidAppUpdatePlatform([
    this._channel = const MethodChannel('com.ateno.app/app_update'),
  ]);

  final MethodChannel _channel;

  @override
  bool get supportsBackgroundDownload => Platform.isAndroid;

  @override
  void setBackgroundListeners({
    void Function(BackgroundDownloadState state)? onStateChanged,
    VoidCallback? onOpenUpdateRequested,
  }) {
    if (onStateChanged == null && onOpenUpdateRequested == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((MethodCall call) async {
      switch (call.method) {
        case 'onDownloadStateChanged':
          final Object? args = call.arguments;
          if (args is Map<Object?, Object?>) {
            onStateChanged?.call(BackgroundDownloadState.fromMap(args));
          }
        case 'onOpenUpdateFromNotification':
          onOpenUpdateRequested?.call();
      }
    });
  }

  @override
  Future<BackgroundDownloadState?> startBackgroundDownload({
    required Uri url,
    required String destinationPath,
    required String expectedSha256,
    required String displayVersion,
    String? tagName,
    int? sizeBytes,
  }) async {
    final Map<Object?, Object?>? raw = await _invoke<Map<Object?, Object?>>(
      'startBackgroundDownload',
      <String, Object?>{
        'url': url.toString(),
        'destinationPath': destinationPath,
        'expectedSha256': expectedSha256,
        'displayVersion': displayVersion,
        'tagName': tagName,
        'sizeBytes': sizeBytes,
      },
    );
    return raw == null ? null : BackgroundDownloadState.fromMap(raw);
  }

  @override
  Future<void> cancelBackgroundDownload() async {
    await _invoke<void>('cancelBackgroundDownload');
  }

  @override
  Future<BackgroundDownloadState?> getBackgroundDownloadStatus() async {
    final Map<Object?, Object?>? raw = await _invoke<Map<Object?, Object?>>(
      'getBackgroundDownloadStatus',
    );
    return raw == null ? null : BackgroundDownloadState.fromMap(raw);
  }

  @override
  Future<void> clearBackgroundDownloadStatus() async {
    await _invoke<void>('clearBackgroundDownloadStatus');
  }

  @override
  Future<int> installedVersionCode() async {
    final int? code = await _invoke<int>('getInstalledVersionCode');
    if (code == null) {
      throw const AppUpdateException(
        'Could not read the installed Android version code.',
      );
    }
    return code;
  }

  @override
  Future<InstalledAppInfo> installedAppInfo() async {
    final Map<Object?, Object?>? raw = await _invoke<Map<Object?, Object?>>(
      'getInstalledAppInfo',
    );
    if (raw == null) {
      throw const AppUpdateException('Could not read installed app metadata.');
    }
    final int code = (raw['versionCode'] as int?) ?? 1;
    final String versionName = (raw['versionName'] as String?) ?? '1.0.0';
    final String packageName =
        (raw['packageName'] as String?) ?? 'com.ateno.app';
    final String? cert = raw['signingCertSha256'] as String?;
    return InstalledAppInfo(
      packageName: packageName,
      versionName: versionName.isNotEmpty ? versionName : '1.0.0',
      versionCode: code,
      signingCertSha256: cert?.toLowerCase(),
    );
  }

  @override
  Future<ApkArchiveInfo?> inspectApkArchive(File apk) async {
    final Map<Object?, Object?>? raw = await _invoke<Map<Object?, Object?>>(
      'inspectApkArchive',
      <String, Object?>{'path': apk.path},
    );
    if (raw == null) return null;
    return ApkArchiveInfo(
      packageName: raw['packageName'] as String? ?? '',
      versionName: raw['versionName'] as String? ?? '',
      versionCode: raw['versionCode'] as int? ?? 0,
      signingCertSha256: (raw['signingCertSha256'] as String?)?.toLowerCase(),
    );
  }

  @override
  Future<String> downloadDirectoryPath() async {
    final String? path = await _invoke<String>('getDownloadDirectory');
    if (path == null || path.isEmpty) {
      throw const AppUpdateException(
        'Could not resolve the update download directory.',
      );
    }
    return path;
  }

  @override
  Future<bool> canRequestPackageInstalls() async {
    final bool? allowed = await _invoke<bool>('canRequestPackageInstalls');
    return allowed ?? false;
  }

  @override
  Future<void> openInstallPermissionSettings() async {
    await _invoke<void>('openInstallPermissionSettings');
  }

  @override
  Future<AppUpdateInstallResult> installApk(File apk) async {
    final String? result = await _invoke<String>(
      'installApk',
      <String, Object?>{'path': apk.path},
    );
    return switch (result) {
      'installLaunched' => AppUpdateInstallResult.installLaunched,
      'permissionRequired' => AppUpdateInstallResult.permissionRequired,
      _ => throw const AppUpdateException('Unexpected installer result.'),
    };
  }

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      throw AppUpdateException(
        error.message ?? 'Android update channel failed: $method',
      );
    } on MissingPluginException {
      throw const AppUpdateException(
        'In-app updates are only available on Android.',
      );
    }
  }
}

Future<String> fetchAppUpdateText(Uri uri) async {
  final HttpClient client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);
  try {
    final HttpClientRequest request = await client.getUrl(uri);
    request.headers.set(HttpHeaders.userAgentHeader, 'Ateno-Updater/1.0');
    if (uri.host.toLowerCase() == 'api.github.com') {
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
    }
    final HttpClientResponse response = await request.close().timeout(
      const Duration(seconds: 20),
    );
    if (response.statusCode == HttpStatus.forbidden ||
        response.statusCode == 429) {
      throw const AppUpdateException(
        'GitHub API rate limit reached. Please try again later.',
      );
    }
    if (response.statusCode == HttpStatus.notFound) {
      throw const AppUpdateException('Update feed was not found (HTTP 404).');
    }
    if (response.statusCode != HttpStatus.ok) {
      throw AppUpdateException(
        'Update server returned HTTP ${response.statusCode}.',
      );
    }
    return await response.transform(utf8.decoder).join();
  } on AppUpdateException {
    rethrow;
  } on TimeoutException {
    throw const AppUpdateException('Timed out while checking for updates.');
  } on SocketException {
    throw const AppUpdateException(
      'No internet connection or update server unreachable.',
    );
  } on Object {
    throw const AppUpdateException('Could not reach the update server.');
  } finally {
    client.close(force: true);
  }
}

Future<AppUpdateDownloadStream> fetchAppUpdateApkStream(
  Uri uri, {
  int resumeFromBytes = 0,
  AppUpdateCancelToken? cancelToken,
}) async {
  if (cancelToken?.isCancelled ?? false) {
    throw const AppUpdateCancelledException();
  }
  final HttpClient client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20);
  cancelToken?.addListener(() => client.close(force: true));

  try {
    final HttpClientRequest request = await client.getUrl(uri);
    request.headers.set(HttpHeaders.userAgentHeader, 'Ateno-Updater/1.0');
    if (resumeFromBytes > 0) {
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=$resumeFromBytes-');
    }
    final HttpClientResponse response = await request.close().timeout(
      const Duration(seconds: 30),
    );

    if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
        resumeFromBytes > 0) {
      client.close(force: true);
      return await fetchAppUpdateApkStream(
        uri,
        resumeFromBytes: 0,
        cancelToken: cancelToken,
      );
    }
    if (response.statusCode == HttpStatus.forbidden ||
        response.statusCode == 429) {
      client.close(force: true);
      throw const AppUpdateException(
        'Download rate limit reached (HTTP 403). Please try again later.',
      );
    }
    if (response.statusCode == HttpStatus.notFound) {
      client.close(force: true);
      throw const AppUpdateException(
        'APK file not found on server (HTTP 404).',
      );
    }

    final bool isResumed =
        resumeFromBytes > 0 && response.statusCode == HttpStatus.partialContent;
    if (response.statusCode != HttpStatus.ok && !isResumed) {
      client.close(force: true);
      throw AppUpdateException(
        'APK download returned HTTP ${response.statusCode}.',
      );
    }

    final int contentLength = response.contentLength;
    final int? totalBytes = contentLength >= 0
        ? (isResumed ? resumeFromBytes + contentLength : contentLength)
        : null;

    final Stream<List<int>> transformed = response.transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (List<int> data, EventSink<List<int>> sink) {
          if (cancelToken?.isCancelled ?? false) {
            client.close(force: true);
            sink.addError(const AppUpdateCancelledException());
            sink.close();
            return;
          }
          sink.add(data);
        },
        handleDone: (EventSink<List<int>> sink) {
          client.close(force: true);
          sink.close();
        },
        handleError:
            (Object error, StackTrace stackTrace, EventSink<List<int>> sink) {
              client.close(force: true);
              if (cancelToken?.isCancelled ?? false) {
                sink.addError(const AppUpdateCancelledException());
              } else {
                sink.addError(error, stackTrace);
              }
              sink.close();
            },
      ),
    );
    return AppUpdateDownloadStream(
      stream: transformed,
      isResumed: isResumed,
      totalBytes: totalBytes,
    );
  } on AppUpdateCancelledException {
    client.close(force: true);
    rethrow;
  } on AppUpdateException {
    client.close(force: true);
    rethrow;
  } on TimeoutException {
    client.close(force: true);
    throw const AppUpdateException('Timed out while downloading APK.');
  } on SocketException {
    client.close(force: true);
    throw const AppUpdateException('Connection lost while downloading APK.');
  } on Object {
    client.close(force: true);
    if (cancelToken?.isCancelled ?? false) {
      throw const AppUpdateCancelledException();
    }
    throw const AppUpdateException('Could not download the APK update.');
  }
}

class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.installed,
    required this.decision,
    this.manifest,
  });

  final InstalledAppInfo installed;
  final AppUpdateManifest? manifest;
  final AppUpdateDecision decision;
}

class AppUpdateService {
  const AppUpdateService({
    required this.fetcher,
    required this.byteFetcher,
    required this.platform,
    this.buildCommit,
    this.buildTime,
  });

  final AppUpdateFetcher fetcher;
  final AppUpdateByteFetcher byteFetcher;
  final AppUpdatePlatform platform;
  final String? buildCommit;
  final DateTime? buildTime;

  Future<InstalledAppInfo> resolveInstalledInfo({
    String? lastInstalledTag,
  }) async {
    InstalledAppInfo base;
    try {
      base = await platform.installedAppInfo();
    } on AppUpdateException catch (err) {
      if (err.message.contains('only available on Android')) {
        rethrow;
      }
      final int code = await platform.installedVersionCode();
      base = InstalledAppInfo(
        packageName: 'com.ateno.app',
        versionName: '1.0.0',
        versionCode: code,
      );
    }
    return base.copyWith(
      buildCommit: buildCommit,
      buildTime: buildTime,
      lastInstalledTag: lastInstalledTag,
    );
  }

  Future<AppUpdateCheckResult> check(
    Uri endpointUri, {
    bool includePrereleases = true,
    String? lastInstalledTag,
  }) async {
    final InstalledAppInfo installed = await resolveInstalledInfo(
      lastInstalledTag: lastInstalledTag,
    );
    final String body = await fetcher(endpointUri);
    final List<AppUpdateManifest> parsed = parseUpdateReleasesPayload(
      body,
      includePrereleases: includePrereleases,
    );
    if (parsed.isEmpty) {
      return AppUpdateCheckResult(
        installed: installed,
        decision: AppUpdateDecision.none,
      );
    }

    parsed.sort(compareManifestPreference);
    AppUpdateManifest chosen = parsed.first;

    // Pick the highest release that qualifies as newer, fetching any attached
    // update.json / manifest.json asset when present.
    AppUpdateManifest? newerCandidate;
    for (final AppUpdateManifest item in parsed) {
      AppUpdateManifest hydrated = item;
      if (item.manifestAssetUrl != null) {
        try {
          final String manifestText = await fetcher(item.manifestAssetUrl!);
          hydrated = item.mergeManifestAsset(
            parseAppUpdateManifest(manifestText),
          );
        } on Object {
          // Fall back to the APK asset + GitHub digest metadata if manifest asset fails.
        }
      }
      if (isUpdateCandidateNewer(installed: installed, candidate: hydrated)) {
        newerCandidate = hydrated;
        chosen = hydrated;
        break;
      }
    }

    final AppUpdateDecision decision = newerCandidate != null
        ? decideAppUpdate(
            installedVersionCode: installed.versionCode,
            manifest: newerCandidate,
            installedInfo: installed,
          )
        : AppUpdateDecision.none;

    return AppUpdateCheckResult(
      installed: installed,
      manifest: chosen,
      decision: decision,
    );
  }

  bool get supportsBackgroundDownload => platform.supportsBackgroundDownload;

  void setBackgroundListeners({
    void Function(BackgroundDownloadState state)? onStateChanged,
    VoidCallback? onOpenUpdateRequested,
  }) {
    platform.setBackgroundListeners(
      onStateChanged: onStateChanged,
      onOpenUpdateRequested: onOpenUpdateRequested,
    );
  }

  Future<File> targetApkFile(AppUpdateManifest manifest) async {
    final String directoryPath = await platform.downloadDirectoryPath();
    final Directory directory = Directory(directoryPath);
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
    final String safeTag = (manifest.tagName ?? 'v${manifest.versionCode}')
        .replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final String sep = Platform.pathSeparator;
    return File('$directoryPath${sep}ateno-$safeTag.apk');
  }

  Future<BackgroundDownloadState?> startBackgroundDownload({
    required AppUpdateManifest manifest,
    InstalledAppInfo? installedInfo,
  }) async {
    if (manifest.sha256.isEmpty) {
      throw const AppUpdateException(
        'Update release is missing a SHA-256 checksum and cannot be verified.',
      );
    }
    final InstalledAppInfo installed =
        installedInfo ?? await resolveInstalledInfo();
    if (!isUpdateCandidateNewer(installed: installed, candidate: manifest)) {
      throw const AppUpdateException(
        'Refusing to install an older or identical version.',
      );
    }
    final File target = await targetApkFile(manifest);
    return platform.startBackgroundDownload(
      url: manifest.apkUrl,
      destinationPath: target.path,
      expectedSha256: manifest.sha256,
      displayVersion: manifest.displayVersion,
      tagName: manifest.tagName,
      sizeBytes: manifest.sizeBytes,
    );
  }

  Future<void> cancelBackgroundDownload() =>
      platform.cancelBackgroundDownload();

  Future<BackgroundDownloadState?> getBackgroundDownloadStatus() =>
      platform.getBackgroundDownloadStatus();

  Future<void> clearBackgroundDownloadStatus() =>
      platform.clearBackgroundDownloadStatus();

  Future<File> verifyDownloadedApkArchive({
    required File apkFile,
    required AppUpdateManifest manifest,
    InstalledAppInfo? installedInfo,
  }) async {
    final InstalledAppInfo installed =
        installedInfo ?? await resolveInstalledInfo();
    try {
      final ApkArchiveInfo? archive = await platform.inspectApkArchive(apkFile);
      if (archive != null) {
        if (archive.packageName != installed.packageName) {
          throw AppUpdateException(
            'APK package ID mismatch (${archive.packageName}).',
          );
        }
        if (archive.versionCode < installed.versionCode) {
          throw AppUpdateException(
            'Refusing downgrade APK (versionCode ${archive.versionCode} < ${installed.versionCode}).',
          );
        }
        if (archive.signingCertSha256 != null &&
            installed.signingCertSha256 != null &&
            archive.signingCertSha256 != installed.signingCertSha256) {
          throw const AppUpdateException(
            'APK signature does not match the installed app (debug vs release '
            'or different signing key). Export a backup, uninstall Ateno, and '
            'install manually.',
          );
        }
      }
      return apkFile;
    } on Object {
      await _deleteIfExists(apkFile);
      rethrow;
    }
  }

  Future<File> downloadAndVerify({
    required AppUpdateManifest manifest,
    InstalledAppInfo? installedInfo,
    AppUpdateProgress? onProgress,
    AppUpdateCancelToken? cancelToken,
  }) async {
    if (manifest.sha256.isEmpty) {
      throw const AppUpdateException(
        'Update release is missing a SHA-256 checksum and cannot be verified.',
      );
    }
    final InstalledAppInfo installed =
        installedInfo ?? await resolveInstalledInfo();
    if (!isUpdateCandidateNewer(installed: installed, candidate: manifest)) {
      throw const AppUpdateException(
        'Refusing to install an older or identical version.',
      );
    }

    final File target = await targetApkFile(manifest);
    final File temp = File('${target.path}.part');

    int resumeFrom = 0;
    if (temp.existsSync()) {
      final int existingLen = temp.lengthSync();
      final int? expected = manifest.sizeBytes;
      if (existingLen > 0 && (expected == null || existingLen < expected)) {
        resumeFrom = existingLen;
      } else {
        await _deleteIfExists(temp);
      }
    }

    IOSink? sink;
    bool keepPartialOnCancel = false;
    try {
      final AppUpdateDownloadStream dl = await byteFetcher(
        manifest.apkUrl,
        resumeFromBytes: resumeFrom,
        cancelToken: cancelToken,
      );
      final int? expectedTotal = manifest.sizeBytes ?? dl.totalBytes;

      if (!dl.isResumed && temp.existsSync()) {
        await _deleteIfExists(temp);
      }

      int received = dl.isResumed && temp.existsSync() ? temp.lengthSync() : 0;
      sink = temp.openWrite(
        mode: dl.isResumed ? FileMode.append : FileMode.writeOnly,
      );

      await for (final List<int> chunk in dl.stream) {
        if (cancelToken?.isCancelled ?? false) {
          keepPartialOnCancel = true;
          throw const AppUpdateCancelledException();
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, expectedTotal);
      }
      if (cancelToken?.isCancelled ?? false) {
        keepPartialOnCancel = true;
        throw const AppUpdateCancelledException();
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (expectedTotal != null && received != expectedTotal) {
        throw AppUpdateException(
          'Downloaded APK is incomplete ($received / $expectedTotal bytes).',
        );
      }

      final String actualSha = await computeFileSha256(temp);
      if (actualSha != manifest.sha256) {
        throw const AppUpdateException(
          'Downloaded APK failed SHA-256 verification.',
        );
      }

      await _deleteIfExists(target);
      final File moved = await temp.rename(target.path);
      return await verifyDownloadedApkArchive(
        apkFile: moved,
        manifest: manifest,
        installedInfo: installed,
      );
    } on AppUpdateCancelledException {
      keepPartialOnCancel = true;
      rethrow;
    } on Object catch (error) {
      if (!keepPartialOnCancel) {
        await _deleteIfExists(temp);
      }
      if (error is AppUpdateException) {
        rethrow;
      }
      throw AppUpdateException('APK download failed: $error');
    } finally {
      if (sink != null) {
        try {
          await sink.close();
        } on Object {
          // Best-effort flush/close when aborted.
        }
      }
    }
  }

  Future<AppUpdateInstallResult> install(File apk) async {
    if (!await platform.canRequestPackageInstalls()) {
      return AppUpdateInstallResult.permissionRequired;
    }
    return platform.installApk(apk);
  }

  Future<bool> canRequestPackageInstalls() =>
      platform.canRequestPackageInstalls();

  Future<void> openInstallPermissionSettings() =>
      platform.openInstallPermissionSettings();
}

Future<String> computeFileSha256(File file) async {
  final _DigestSink digestSink = _DigestSink();
  final ByteConversionSink hashSink = sha256.startChunkedConversion(digestSink);
  await for (final List<int> chunk in file.openRead()) {
    hashSink.add(chunk);
  }
  hashSink.close();
  return digestSink.value?.toString().toLowerCase() ?? '';
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

Future<void> _deleteIfExists(File file) async {
  try {
    if (file.existsSync()) {
      await file.delete();
    }
  } on FileSystemException {
    // Best-effort cleanup of a failed or corrupted file.
  }
}

/// Persisted settings and throttle helpers for in-app updates.
class AppUpdatePreferences {
  const AppUpdatePreferences._();

  static const Duration autoCheckInterval = Duration(hours: 12);

  static Future<bool> getIncludePrereleases() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefUpdateIncludePrereleases) ?? true;
  }

  static Future<void> setIncludePrereleases(bool value) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefUpdateIncludePrereleases, value);
  }

  static Future<DateTime?> getLastCheckTime() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final int? ms = prefs.getInt(prefUpdateLastCheckMs);
    if (ms == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  static Future<void> setLastCheckTime(DateTime time) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      prefUpdateLastCheckMs,
      time.toUtc().millisecondsSinceEpoch,
    );
  }

  static Future<String?> getDismissedTag() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getString(prefUpdateDismissedTag);
  }

  static Future<void> setDismissedTag(String? tag) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (tag == null) {
      await prefs.remove(prefUpdateDismissedTag);
    } else {
      await prefs.setString(prefUpdateDismissedTag, tag);
    }
  }

  static Future<String?> getLastInstalledTag() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getString(prefUpdateLastInstalledTag);
  }

  static Future<void> setLastInstalledTag(String? tag) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (tag == null) {
      await prefs.remove(prefUpdateLastInstalledTag);
    } else {
      await prefs.setString(prefUpdateLastInstalledTag, tag);
    }
  }
}

/// Default user-facing message shown when release notes are empty or only
/// contain internal release metadata.
const String defaultUpdateWhatsNewFallback =
    'Bug fixes and stability improvements.';

/// Parses raw GitHub release notes / markdown into a clean, concise user-facing
/// summary without prerelease/signing metadata, raw markdown formatting, or
/// URL dumps.
String sanitizeUpdateReleaseNotes(String? raw, {int maxLength = 320}) {
  if (raw == null || raw.trim().isEmpty) {
    return defaultUpdateWhatsNewFallback;
  }

  final List<String> lines = raw.replaceAll('\r\n', '\n').split('\n');
  final RegExp whatsNewHeading = RegExp(
    r'^\s{0,3}#{1,6}\s*(?:what\s*[’\x27]?s\s+new|highlights|changes|release\s+notes)\b.*$',
    caseSensitive: false,
  );
  final RegExp anyHeading = RegExp(r'^\s{0,3}#{1,6}\s+');
  final RegExp horizontalRule = RegExp(r'^\s*(?:[-*_]\s*){3,}$');
  final RegExp metadataLine = RegExp(
    r'(?:^\s*[-*•]?\s*\*\*\s*(?:APK|Signing|Verification|Tests?|Commit|Branch|PR|Tag)\b|^\s*(?:APK|SHA-256|SHA256|Signing|Commit|Branch|Tag)\s*:|phone-test prerelease build|master untouched|all prs remain open|uninstall any old release-signed)',
    caseSensitive: false,
  );

  List<String> scopedLines = lines;
  final int whatsNewIndex = lines.indexWhere(whatsNewHeading.hasMatch);
  if (whatsNewIndex != -1) {
    final List<String> extracted = <String>[];
    for (int i = whatsNewIndex + 1; i < lines.length; i++) {
      final String line = lines[i];
      if (horizontalRule.hasMatch(line) || anyHeading.hasMatch(line)) {
        break;
      }
      extracted.add(line);
    }
    if (extracted.any((String l) => l.trim().isNotEmpty)) {
      scopedLines = extracted;
    }
  }

  final List<String> cleaned = <String>[];
  for (final String rawLine in scopedLines) {
    String line = rawLine.trim();
    if (line.isEmpty || horizontalRule.hasMatch(line)) {
      continue;
    }
    if (metadataLine.hasMatch(line)) {
      continue;
    }
    // Strip markdown heading markers, blockquotes, HTML tags, links, formatting.
    line = line.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
    line = line.replaceFirst(RegExp(r'^>\s*'), '');
    line = line.replaceAll(RegExp(r'<[^>]+>'), '');
    line = line.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\((?:[^)]+)\)'),
      (Match m) => m.group(1) ?? '',
    );
    line = line.replaceAll(RegExp(r'\*\*|__|~~|`'), '');
    // Skip bare URL lines or empty punctuation lines after stripping.
    if (RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(line)) {
      continue;
    }
    // Normalize list bullets (`- `, `* `, `1. `) into `• `.
    final RegExpMatch? bulletMatch = RegExp(
      r'^(?:[-*+•]|\d+\.)\s+(.+)$',
    ).firstMatch(line);
    if (bulletMatch != null) {
      final String item = (bulletMatch.group(1) ?? '').trim();
      if (item.isEmpty || metadataLine.hasMatch(item)) continue;
      line = '• $item';
    }
    line = line.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    if (line.isEmpty) continue;
    cleaned.add(line);
    if (cleaned.length >= 5) break;
  }

  if (cleaned.isEmpty) {
    return defaultUpdateWhatsNewFallback;
  }

  final String combined = cleaned.join('\n');
  if (combined.length <= maxLength) {
    return combined;
  }

  final String slice = combined.substring(0, maxLength - 1);
  final int lastBreak = slice.lastIndexOf(RegExp(r'[\s\n]'));
  final String truncated =
      (lastBreak > maxLength ~/ 2 ? slice.substring(0, lastBreak) : slice)
          .trimRight();
  return '$truncated…';
}

final Provider<AppUpdateConfig> appUpdateConfigProvider =
    Provider<AppUpdateConfig>((ref) => AppUpdateConfig.fromEnvironment());

final Provider<AppUpdatePlatform> appUpdatePlatformProvider =
    Provider<AppUpdatePlatform>((ref) => const AndroidAppUpdatePlatform());

final Provider<AppUpdateService> appUpdateServiceProvider =
    Provider<AppUpdateService>((ref) {
      final AppUpdatePlatform platform = ref.watch(appUpdatePlatformProvider);
      final AppUpdateConfig config = ref.watch(appUpdateConfigProvider);
      return AppUpdateService(
        fetcher: fetchAppUpdateText,
        byteFetcher: fetchAppUpdateApkStream,
        platform: platform,
        buildCommit: config.buildCommit,
        buildTime: config.buildTime,
      );
    });
