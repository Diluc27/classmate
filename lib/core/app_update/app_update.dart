import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/constants.dart';

typedef AppUpdateFetcher = Future<String> Function(Uri uri);
typedef AppUpdateByteFetcher =
    Future<Stream<List<int>>> Function(
      Uri uri,
      void Function(int? totalBytes) onTotalBytes,
    );
typedef AppUpdateProgress = void Function(int receivedBytes, int? totalBytes);

enum AppUpdateDecision { none, optional, mandatory }

enum AppUpdateInstallResult { installLaunched, permissionRequired }

class AppUpdateException implements Exception {
  const AppUpdateException(this.message);

  final String message;

  @override
  String toString() => 'AppUpdateException: $message';
}

const Set<String> _localUpdateHosts = <String>{
  'localhost',
  '127.0.0.1',
  '10.0.2.2',
};

/// Update URLs must use HTTPS. Plain HTTP is only accepted for local
/// development servers reachable from the host or Android emulator.
bool isAllowedAppUpdateUri(Uri uri) {
  if (!uri.isAbsolute || uri.host.isEmpty) return false;
  if (uri.scheme == 'https') return true;
  if (uri.scheme != 'http') return false;
  return _localUpdateHosts.contains(uri.host.toLowerCase());
}

/// Custom update manifest published alongside a release APK.
/// JSON fields: versionCode, versionName, apkUrl, sha256, mandatory,
/// minSupportedVersionCode, releaseNotes.
class AppUpdateManifest {
  const AppUpdateManifest({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    required this.sha256,
    this.mandatory = false,
    this.minSupportedVersionCode,
    this.releaseNotes,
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
    final String digest = _requireString(json, 'sha256').toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
      throw const AppUpdateException(
        'Manifest sha256 must be 64 hexadecimal characters.',
      );
    }
    final Object? rawMandatory = json['mandatory'];
    if (rawMandatory != null && rawMandatory is! bool) {
      throw const AppUpdateException('Manifest mandatory must be a boolean.');
    }
    final int? minSupportedVersionCode = _optionalPositiveInt(
      json,
      'minSupportedVersionCode',
    );
    final Object? rawNotes = json['releaseNotes'];
    if (rawNotes != null && rawNotes is! String) {
      throw const AppUpdateException('Manifest releaseNotes must be a string.');
    }
    final String? releaseNotes =
        rawNotes is String && rawNotes.trim().isNotEmpty
        ? rawNotes.trim()
        : null;
    return AppUpdateManifest(
      versionCode: versionCode,
      versionName: versionName,
      apkUrl: parsedApkUrl,
      sha256: digest,
      mandatory: rawMandatory is bool ? rawMandatory : false,
      minSupportedVersionCode: minSupportedVersionCode,
      releaseNotes: releaseNotes,
    );
  }

  final int versionCode;
  final String versionName;
  final Uri apkUrl;
  final String sha256;
  final bool mandatory;
  final int? minSupportedVersionCode;
  final String? releaseNotes;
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

AppUpdateDecision decideAppUpdate({
  required int installedVersionCode,
  required AppUpdateManifest manifest,
}) {
  if (manifest.versionCode <= installedVersionCode) {
    return AppUpdateDecision.none;
  }
  final int? minSupported = manifest.minSupportedVersionCode;
  if (manifest.mandatory ||
      (minSupported != null && installedVersionCode < minSupported)) {
    return AppUpdateDecision.mandatory;
  }
  return AppUpdateDecision.optional;
}

const String _manifestUrlDefine = String.fromEnvironment(
  'ATENO_UPDATE_MANIFEST_URL',
);

/// Compile-time update configuration. Checks are disabled unless the build
/// supplies `--dart-define=ATENO_UPDATE_MANIFEST_URL=...`.
class AppUpdateConfig {
  const AppUpdateConfig({this.manifestUrl});

  final Uri? manifestUrl;

  bool get enabled => manifestUrl != null;

  factory AppUpdateConfig.fromEnvironment({Map<String, String>? values}) {
    final String raw =
        ((values ?? const <String, String>{})['ATENO_UPDATE_MANIFEST_URL'] ??
                _manifestUrlDefine)
            .trim();
    if (raw.isEmpty) {
      return const AppUpdateConfig();
    }
    final Uri? uri = Uri.tryParse(raw);
    if (uri == null || !isAllowedAppUpdateUri(uri)) {
      throw const AppUpdateException(
        'ATENO_UPDATE_MANIFEST_URL must be an HTTPS URL (HTTP is allowed '
        'only for localhost, 127.0.0.1 or 10.0.2.2).',
      );
    }
    return AppUpdateConfig(manifestUrl: uri);
  }
}

/// Native Android capabilities needed by the in-app updater.
abstract interface class AppUpdatePlatform {
  Future<int> installedVersionCode();
  Future<String> downloadDirectoryPath();
  Future<bool> canRequestPackageInstalls();
  Future<void> openInstallPermissionSettings();
  Future<AppUpdateInstallResult> installApk(File apk);
}

/// MethodChannel bridge implemented in `MainActivity.kt`.
class AndroidAppUpdatePlatform implements AppUpdatePlatform {
  const AndroidAppUpdatePlatform([
    this._channel = const MethodChannel('com.ateno.app/app_update'),
  ]);

  final MethodChannel _channel;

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

Future<String> fetchAppUpdateManifestText(Uri uri) async {
  final HttpClient client = HttpClient();
  try {
    final HttpClientRequest request = await client.getUrl(uri);
    final HttpClientResponse response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw AppUpdateException(
        'Update server returned HTTP ${response.statusCode}.',
      );
    }
    return await response.transform(utf8.decoder).join();
  } on AppUpdateException {
    rethrow;
  } on Object {
    throw const AppUpdateException('Could not reach the update server.');
  } finally {
    client.close(force: true);
  }
}

Future<Stream<List<int>>> fetchAppUpdateApkStream(
  Uri uri,
  void Function(int? totalBytes) onTotalBytes,
) async {
  final HttpClient client = HttpClient();
  try {
    final HttpClientRequest request = await client.getUrl(uri);
    final HttpClientResponse response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      client.close(force: true);
      throw AppUpdateException(
        'APK download returned HTTP ${response.statusCode}.',
      );
    }
    final int contentLength = response.contentLength;
    onTotalBytes(contentLength >= 0 ? contentLength : null);
    return response.transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (List<int> data, EventSink<List<int>> sink) {
          sink.add(data);
        },
        handleDone: (EventSink<List<int>> sink) {
          client.close(force: true);
          sink.close();
        },
        handleError:
            (Object error, StackTrace stackTrace, EventSink<List<int>> sink) {
              client.close(force: true);
              sink.addError(error, stackTrace);
              sink.close();
            },
      ),
    );
  } on AppUpdateException {
    client.close(force: true);
    rethrow;
  } on Object {
    client.close(force: true);
    throw const AppUpdateException('Could not reach the update server.');
  }
}

class AppUpdateCheckResult {
  const AppUpdateCheckResult({required this.manifest, required this.decision});

  final AppUpdateManifest manifest;
  final AppUpdateDecision decision;
}

/// Returns whether the update prompt should be shown for [result] given an
/// optional [dismissedVersionCode] previously deferred with "Later".
bool shouldShowAppUpdatePrompt({
  required AppUpdateCheckResult result,
  required int? dismissedVersionCode,
}) {
  if (result.decision == AppUpdateDecision.none) return false;
  if (result.decision == AppUpdateDecision.mandatory) return true;
  return dismissedVersionCode != result.manifest.versionCode;
}

/// Persists the `versionCode` explicitly deferred via "Later".
abstract interface class AppUpdateDismissalStore {
  Future<int?> getDismissedVersionCode();
  Future<void> setDismissedVersionCode(int versionCode);
}

class SharedPreferencesAppUpdateDismissalStore
    implements AppUpdateDismissalStore {
  const SharedPreferencesAppUpdateDismissalStore();

  @override
  Future<int?> getDismissedVersionCode() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getInt(prefUpdateLaterVersionCode);
  }

  @override
  Future<void> setDismissedVersionCode(int versionCode) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setInt(prefUpdateLaterVersionCode, versionCode);
  }
}

class AppUpdateService {
  const AppUpdateService({
    required this.fetcher,
    required this.byteFetcher,
    required this.platform,
  });

  final AppUpdateFetcher fetcher;
  final AppUpdateByteFetcher byteFetcher;
  final AppUpdatePlatform platform;

  Future<AppUpdateCheckResult> check(Uri manifestUri) async {
    final String body = await fetcher(manifestUri);
    final AppUpdateManifest manifest = parseAppUpdateManifest(body);
    final int installed = await platform.installedVersionCode();
    return AppUpdateCheckResult(
      manifest: manifest,
      decision: decideAppUpdate(
        installedVersionCode: installed,
        manifest: manifest,
      ),
    );
  }

  Future<File> downloadAndVerify({
    required AppUpdateManifest manifest,
    AppUpdateProgress? onProgress,
  }) async {
    final int installed = await platform.installedVersionCode();
    if (manifest.versionCode <= installed) {
      throw const AppUpdateException(
        'Refusing to install an older or identical version.',
      );
    }
    final String directoryPath = await platform.downloadDirectoryPath();
    final Directory directory = Directory(directoryPath);
    await directory.create(recursive: true);
    final String separator = Platform.pathSeparator;
    final File target = File(
      '${directory.path}$separator'
      'ateno-${manifest.versionCode}.apk',
    );
    final File temp = File('${target.path}.part');
    await _deleteIfExists(temp);

    IOSink? sink;
    try {
      int? totalBytes;
      final Stream<List<int>> stream = await byteFetcher(manifest.apkUrl, (
        int? total,
      ) {
        totalBytes = total;
      });
      sink = temp.openWrite();
      final _DigestSink digestSink = _DigestSink();
      final ByteConversionSink hashSink = sha256.startChunkedConversion(
        digestSink,
      );
      int received = 0;
      await for (final List<int> chunk in stream) {
        sink.add(chunk);
        hashSink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, totalBytes);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      hashSink.close();
      final String actual = digestSink.value?.toString() ?? '';
      if (actual != manifest.sha256) {
        throw const AppUpdateException(
          'Downloaded APK failed SHA-256 verification.',
        );
      }
      if (target.existsSync()) {
        await target.delete();
      }
      return await temp.rename(target.path);
    } on Object catch (error) {
      if (sink != null) {
        try {
          await sink.close();
        } on Object {
          // The stream already failed; cleanup below still removes the file.
        }
      }
      await _deleteIfExists(temp);
      if (error is AppUpdateException) {
        rethrow;
      }
      throw AppUpdateException('APK download failed: $error');
    }
  }

  Future<AppUpdateInstallResult> install(File apk) async {
    if (!await platform.canRequestPackageInstalls()) {
      return AppUpdateInstallResult.permissionRequired;
    }
    return platform.installApk(apk);
  }

  Future<void> openInstallPermissionSettings() =>
      platform.openInstallPermissionSettings();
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
    // Best-effort cleanup of a failed or partial download.
  }
}

final Provider<AppUpdateConfig> appUpdateConfigProvider =
    Provider<AppUpdateConfig>((ref) => AppUpdateConfig.fromEnvironment());

final Provider<AppUpdatePlatform> appUpdatePlatformProvider =
    Provider<AppUpdatePlatform>((ref) => const AndroidAppUpdatePlatform());

final Provider<AppUpdateDismissalStore> appUpdateDismissalStoreProvider =
    Provider<AppUpdateDismissalStore>(
      (ref) => const SharedPreferencesAppUpdateDismissalStore(),
    );

final Provider<AppUpdateService> appUpdateServiceProvider =
    Provider<AppUpdateService>((ref) {
      final AppUpdatePlatform platform = ref.watch(appUpdatePlatformProvider);
      return AppUpdateService(
        fetcher: fetchAppUpdateManifestText,
        byteFetcher: fetchAppUpdateApkStream,
        platform: platform,
      );
    });
