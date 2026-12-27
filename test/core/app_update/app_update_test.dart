import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ateno/core/app_update/app_update.dart';

const String _validSha =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

Map<String, dynamic> _validJson({
  Map<String, dynamic> overrides = const <String, dynamic>{},
}) => <String, dynamic>{
  'versionCode': 2,
  'versionName': '1.0.1',
  'apkUrl': 'https://example.com/ateno-1.0.1.apk',
  'sha256': _validSha,
  ...overrides,
};

AppUpdateManifest _manifest({
  int versionCode = 2,
  String versionName = '1.0.1',
  String apkUrl = 'https://example.com/ateno-1.0.1.apk',
  String sha256 = _validSha,
  bool mandatory = false,
  int? minSupportedVersionCode,
  String? releaseNotes,
}) => AppUpdateManifest(
  versionCode: versionCode,
  versionName: versionName,
  apkUrl: Uri.parse(apkUrl),
  sha256: sha256,
  mandatory: mandatory,
  minSupportedVersionCode: minSupportedVersionCode,
  releaseNotes: releaseNotes,
);

class _FakePlatform implements AppUpdatePlatform {
  _FakePlatform({
    this.installed = 1,
    this.directoryPath = '',
    this.canInstall = true,
  });

  int installed;
  String directoryPath;
  bool canInstall;
  int settingsOpened = 0;
  final List<File> installedApks = <File>[];

  @override
  Future<int> installedVersionCode() async => installed;

  @override
  Future<String> downloadDirectoryPath() async => directoryPath;

  @override
  Future<bool> canRequestPackageInstalls() async => canInstall;

  @override
  Future<void> openInstallPermissionSettings() async {
    settingsOpened += 1;
  }

  @override
  Future<AppUpdateInstallResult> installApk(File apk) async {
    installedApks.add(apk);
    return AppUpdateInstallResult.installLaunched;
  }
}

Future<Directory> _tempDirectory() async {
  final Directory directory = await Directory.systemTemp.createTemp(
    'ateno_app_update_test_',
  );
  addTearDown(() async {
    if (directory.existsSync()) {
      await directory.delete(recursive: true);
    }
  });
  return directory;
}

void main() {
  group('AppUpdateManifest', () {
    test('parses all fields and normalises the sha256', () {
      final AppUpdateManifest manifest = parseAppUpdateManifest(
        jsonEncode(
          _validJson(
            overrides: <String, dynamic>{
              'sha256': _validSha.toUpperCase(),
              'mandatory': true,
              'minSupportedVersionCode': 2,
              'releaseNotes': '  Fixes and improvements.  ',
            },
          ),
        ),
      );

      expect(manifest.versionCode, 2);
      expect(manifest.versionName, '1.0.1');
      expect(manifest.apkUrl, Uri.parse('https://example.com/ateno-1.0.1.apk'));
      expect(manifest.sha256, _validSha);
      expect(manifest.mandatory, isTrue);
      expect(manifest.minSupportedVersionCode, 2);
      expect(manifest.releaseNotes, 'Fixes and improvements.');
    });

    test('defaults optional fields', () {
      final AppUpdateManifest manifest = AppUpdateManifest.fromJson(
        _validJson(),
      );

      expect(manifest.mandatory, isFalse);
      expect(manifest.minSupportedVersionCode, isNull);
      expect(manifest.releaseNotes, isNull);
    });

    test('accepts http only for local development hosts', () {
      for (final String host in <String>[
        'localhost',
        '127.0.0.1',
        '10.0.2.2',
      ]) {
        final AppUpdateManifest manifest = AppUpdateManifest.fromJson(
          _validJson(
            overrides: <String, dynamic>{
              'apkUrl': 'http://$host:8000/ateno.apk',
            },
          ),
        );
        expect(manifest.apkUrl.host, host);
      }
      for (final String url in <String>[
        'http://example.com/ateno.apk',
        'http://192.168.1.10/ateno.apk',
        'ftp://example.com/ateno.apk',
        '/relative/ateno.apk',
        'not a url',
      ]) {
        expect(
          () => AppUpdateManifest.fromJson(
            _validJson(overrides: <String, dynamic>{'apkUrl': url}),
          ),
          throwsA(isA<AppUpdateException>()),
          reason: url,
        );
      }
    });

    test('rejects invalid manifest payloads', () {
      expect(
        () => parseAppUpdateManifest('not json'),
        throwsA(isA<AppUpdateException>()),
      );
      expect(
        () => parseAppUpdateManifest('[]'),
        throwsA(isA<AppUpdateException>()),
      );
      expect(
        () => parseAppUpdateManifest('{}'),
        throwsA(isA<AppUpdateException>()),
      );

      final List<Map<String, dynamic>> invalid = <Map<String, dynamic>>[
        _validJson(overrides: <String, dynamic>{'versionCode': 0}),
        _validJson(overrides: <String, dynamic>{'versionCode': -3}),
        _validJson(overrides: <String, dynamic>{'versionCode': '2'}),
        _validJson(overrides: <String, dynamic>{'versionName': '   '}),
        _validJson(overrides: <String, dynamic>{'sha256': 'abc123'}),
        _validJson(overrides: <String, dynamic>{'sha256': 'g' * 64}),
        _validJson(overrides: <String, dynamic>{'mandatory': 'yes'}),
        _validJson(overrides: <String, dynamic>{'minSupportedVersionCode': 0}),
        _validJson(
          overrides: <String, dynamic>{'minSupportedVersionCode': '2'},
        ),
        _validJson(overrides: <String, dynamic>{'releaseNotes': 42}),
      ];
      for (final Map<String, dynamic> json in invalid) {
        expect(
          () => AppUpdateManifest.fromJson(json),
          throwsA(isA<AppUpdateException>()),
          reason: json.toString(),
        );
      }
    });
  });

  group('decideAppUpdate', () {
    test('returns none when the manifest is not newer', () {
      expect(
        decideAppUpdate(
          installedVersionCode: 2,
          manifest: _manifest(versionCode: 2),
        ),
        AppUpdateDecision.none,
      );
      expect(
        decideAppUpdate(
          installedVersionCode: 3,
          manifest: _manifest(versionCode: 2),
        ),
        AppUpdateDecision.none,
      );
    });

    test('returns optional for a newer non-mandatory release', () {
      expect(
        decideAppUpdate(
          installedVersionCode: 1,
          manifest: _manifest(versionCode: 2, minSupportedVersionCode: 1),
        ),
        AppUpdateDecision.optional,
      );
      expect(
        decideAppUpdate(
          installedVersionCode: 2,
          manifest: _manifest(versionCode: 3, minSupportedVersionCode: 2),
        ),
        AppUpdateDecision.optional,
      );
    });

    test('returns mandatory when flagged or below minSupportedVersionCode', () {
      expect(
        decideAppUpdate(
          installedVersionCode: 1,
          manifest: _manifest(versionCode: 2, mandatory: true),
        ),
        AppUpdateDecision.mandatory,
      );
      expect(
        decideAppUpdate(
          installedVersionCode: 1,
          manifest: _manifest(versionCode: 2, minSupportedVersionCode: 2),
        ),
        AppUpdateDecision.mandatory,
      );
    });
  });

  group('AppUpdateConfig', () {
    test('is disabled by default', () {
      final AppUpdateConfig config = AppUpdateConfig.fromEnvironment(
        values: const <String, String>{},
      );
      expect(config.enabled, isFalse);
      expect(config.manifestUrl, isNull);
    });

    test('parses https and local http manifest URLs', () {
      final AppUpdateConfig https = AppUpdateConfig.fromEnvironment(
        values: const <String, String>{
          'ATENO_UPDATE_MANIFEST_URL': 'https://example.com/manifest.json',
        },
      );
      expect(https.enabled, isTrue);
      expect(https.manifestUrl, Uri.parse('https://example.com/manifest.json'));

      final AppUpdateConfig local = AppUpdateConfig.fromEnvironment(
        values: const <String, String>{
          'ATENO_UPDATE_MANIFEST_URL': 'http://10.0.2.2:8000/manifest.json',
        },
      );
      expect(local.enabled, isTrue);
      expect(local.manifestUrl?.host, '10.0.2.2');
    });

    test('rejects insecure or malformed manifest URLs', () {
      for (final String raw in <String>[
        'http://example.com/manifest.json',
        'ftp://example.com/manifest.json',
        'not a url',
      ]) {
        expect(
          () => AppUpdateConfig.fromEnvironment(
            values: <String, String>{'ATENO_UPDATE_MANIFEST_URL': raw},
          ),
          throwsA(isA<AppUpdateException>()),
          reason: raw,
        );
      }
    });
  });

  group('AppUpdateService.check', () {
    test('fetches, parses and decides using the installed version', () async {
      Uri? requested;
      final _FakePlatform platform = _FakePlatform(installed: 1);
      final AppUpdateService service = AppUpdateService(
        fetcher: (Uri uri) async {
          requested = uri;
          return jsonEncode(_validJson());
        },
        byteFetcher: (Uri uri, void Function(int?) onTotalBytes) async =>
            const Stream<List<int>>.empty(),
        platform: platform,
      );

      final AppUpdateCheckResult result = await service.check(
        Uri.parse('https://example.com/manifest.json'),
      );

      expect(requested, Uri.parse('https://example.com/manifest.json'));
      expect(result.manifest.versionCode, 2);
      expect(result.decision, AppUpdateDecision.optional);
    });

    test('returns none for an older manifest', () async {
      final AppUpdateService service = AppUpdateService(
        fetcher: (Uri uri) async => jsonEncode(_validJson()),
        byteFetcher: (Uri uri, void Function(int?) onTotalBytes) async =>
            const Stream<List<int>>.empty(),
        platform: _FakePlatform(installed: 5),
      );

      final AppUpdateCheckResult result = await service.check(
        Uri.parse('https://example.com/manifest.json'),
      );
      expect(result.decision, AppUpdateDecision.none);
    });

    test('propagates fetch and validation failures', () async {
      final AppUpdateService failingFetch = AppUpdateService(
        fetcher: (Uri uri) async => throw const AppUpdateException('offline'),
        byteFetcher: (Uri uri, void Function(int?) onTotalBytes) async =>
            const Stream<List<int>>.empty(),
        platform: _FakePlatform(),
      );
      await expectLater(
        failingFetch.check(Uri.parse('https://example.com/manifest.json')),
        throwsA(
          isA<AppUpdateException>().having(
            (AppUpdateException error) => error.message,
            'message',
            'offline',
          ),
        ),
      );

      final AppUpdateService badManifest = AppUpdateService(
        fetcher: (Uri uri) async => '{',
        byteFetcher: (Uri uri, void Function(int?) onTotalBytes) async =>
            const Stream<List<int>>.empty(),
        platform: _FakePlatform(),
      );
      await expectLater(
        badManifest.check(Uri.parse('https://example.com/manifest.json')),
        throwsA(isA<AppUpdateException>()),
      );
    });
  });

  group('AppUpdateService.downloadAndVerify', () {
    test('downloads with progress and verifies a matching hash', () async {
      final Directory directory = await _tempDirectory();
      final List<int> payload = utf8.encode('pretend apk bytes');
      final String digest = sha256.convert(payload).toString();
      final _FakePlatform platform = _FakePlatform(
        installed: 1,
        directoryPath: directory.path,
      );
      final List<({int received, int? total})> progress =
          <({int received, int? total})>[];
      int? reportedTotal;
      final AppUpdateService service = AppUpdateService(
        fetcher: (Uri uri) async => '',
        byteFetcher: (Uri uri, void Function(int?) onTotalBytes) async {
          onTotalBytes(payload.length);
          return Stream<List<int>>.fromIterable(<List<int>>[
            payload.sublist(0, 5),
            payload.sublist(5),
          ]);
        },
        platform: platform,
      );
      final AppUpdateManifest manifest = _manifest(
        versionCode: 2,
        sha256: digest,
      );

      final File apk = await service.downloadAndVerify(
        manifest: manifest,
        onProgress: (int received, int? total) {
          reportedTotal = total;
          progress.add((received: received, total: total));
        },
      );

      expect(apk.path, endsWith('ateno-2.apk'));
      expect(await apk.readAsBytes(), payload);
      expect(apk.path.endsWith('.part'), isFalse);
      expect(File('${apk.path}.part').existsSync(), isFalse);
      expect(reportedTotal, payload.length);
      expect(progress.map((p) => p.received), <int>[5, payload.length]);
      expect(progress.last.total, payload.length);
    });

    test('deletes the download and errors on hash mismatch', () async {
      final Directory directory = await _tempDirectory();
      final List<int> payload = utf8.encode('tampered apk bytes');
      final AppUpdateService service = AppUpdateService(
        fetcher: (Uri uri) async => '',
        byteFetcher: (Uri uri, void Function(int?) onTotalBytes) async {
          onTotalBytes(payload.length);
          return Stream<List<int>>.fromIterable(<List<int>>[payload]);
        },
        platform: _FakePlatform(installed: 1, directoryPath: directory.path),
      );
      final AppUpdateManifest manifest = _manifest(
        versionCode: 2,
        sha256: _validSha,
      );

      await expectLater(
        service.downloadAndVerify(manifest: manifest),
        throwsA(
          isA<AppUpdateException>().having(
            (AppUpdateException error) => error.message,
            'message',
            contains('SHA-256'),
          ),
        ),
      );

      final List<String> remaining = directory
          .listSync()
          .map((FileSystemEntity entity) => entity.path)
          .toList();
      expect(remaining, isEmpty);
    });

    test('refuses to download a downgrade or identical version', () async {
      final Directory directory = await _tempDirectory();
      var byteFetchCalls = 0;
      final AppUpdateService service = AppUpdateService(
        fetcher: (Uri uri) async => '',
        byteFetcher: (Uri uri, void Function(int?) onTotalBytes) async {
          byteFetchCalls += 1;
          return const Stream<List<int>>.empty();
        },
        platform: _FakePlatform(installed: 2, directoryPath: directory.path),
      );

      for (final int versionCode in <int>[1, 2]) {
        await expectLater(
          service.downloadAndVerify(
            manifest: _manifest(versionCode: versionCode),
          ),
          throwsA(
            isA<AppUpdateException>().having(
              (AppUpdateException error) => error.message,
              'message',
              contains('Refusing'),
            ),
          ),
        );
      }
      expect(byteFetchCalls, 0);
      expect(directory.listSync(), isEmpty);
    });
  });

  group('AppUpdateService install permission flow', () {
    test(
      'returns permissionRequired without launching the installer',
      () async {
        final _FakePlatform platform = _FakePlatform(canInstall: false);
        final AppUpdateService service = AppUpdateService(
          fetcher: (Uri uri) async => '',
          byteFetcher: (Uri uri, void Function(int?) onTotalBytes) async =>
              const Stream<List<int>>.empty(),
          platform: platform,
        );
        final File apk = File('ateno-2.apk');

        expect(
          await service.install(apk),
          AppUpdateInstallResult.permissionRequired,
        );
        expect(platform.installedApks, isEmpty);

        await service.openInstallPermissionSettings();
        expect(platform.settingsOpened, 1);
      },
    );

    test('launches the installer once permission is granted', () async {
      final _FakePlatform platform = _FakePlatform(canInstall: true);
      final AppUpdateService service = AppUpdateService(
        fetcher: (Uri uri) async => '',
        byteFetcher: (Uri uri, void Function(int?) onTotalBytes) async =>
            const Stream<List<int>>.empty(),
        platform: platform,
      );
      final File apk = File('ateno-2.apk');

      expect(
        await service.install(apk),
        AppUpdateInstallResult.installLaunched,
      );
      expect(platform.installedApks, <File>[apk]);
    });
  });

  group('AndroidAppUpdatePlatform', () {
    test('maps MethodChannel calls and arguments', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const MethodChannel channel = MethodChannel('com.ateno.app/app_update');
      final List<MethodCall> calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            calls.add(call);
            return switch (call.method) {
              'getInstalledVersionCode' => 7,
              'getDownloadDirectory' => '/data/cache/updates',
              'canRequestPackageInstalls' => true,
              'openInstallPermissionSettings' => null,
              'installApk' => 'installLaunched',
              _ => null,
            };
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      const AndroidAppUpdatePlatform platform = AndroidAppUpdatePlatform();
      expect(await platform.installedVersionCode(), 7);
      expect(await platform.downloadDirectoryPath(), '/data/cache/updates');
      expect(await platform.canRequestPackageInstalls(), isTrue);
      await platform.openInstallPermissionSettings();
      final File apk = File('/data/cache/updates/ateno-2.apk');
      expect(
        await platform.installApk(apk),
        AppUpdateInstallResult.installLaunched,
      );

      expect(calls.map((MethodCall call) => call.method), <String>[
        'getInstalledVersionCode',
        'getDownloadDirectory',
        'canRequestPackageInstalls',
        'openInstallPermissionSettings',
        'installApk',
      ]);
      final MethodCall installCall = calls.last;
      expect(
        (installCall.arguments as Map<Object?, Object?>)['path'],
        apk.path,
      );
    });

    test('maps permissionRequired and reports missing plugins', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const MethodChannel channel = MethodChannel('com.ateno.app/app_update');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            if (call.method == 'installApk') return 'permissionRequired';
            if (call.method == 'canRequestPackageInstalls') return false;
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      const AndroidAppUpdatePlatform platform = AndroidAppUpdatePlatform();
      expect(await platform.canRequestPackageInstalls(), isFalse);
      expect(
        await platform.installApk(File('ateno-2.apk')),
        AppUpdateInstallResult.permissionRequired,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      await expectLater(
        platform.installedVersionCode(),
        throwsA(isA<AppUpdateException>()),
      );
    });
  });

  group('shouldShowAppUpdatePrompt & SharedPreferencesAppUpdateDismissalStore', () {
    test('suppresses only optional updates matching the deferred version', () {
      final AppUpdateCheckResult noneResult = AppUpdateCheckResult(
        manifest: _manifest(versionCode: 2),
        decision: AppUpdateDecision.none,
      );
      final AppUpdateCheckResult optionalResult = AppUpdateCheckResult(
        manifest: _manifest(versionCode: 2),
        decision: AppUpdateDecision.optional,
      );
      final AppUpdateCheckResult mandatoryResult = AppUpdateCheckResult(
        manifest: _manifest(versionCode: 2, mandatory: true),
        decision: AppUpdateDecision.mandatory,
      );

      expect(
        shouldShowAppUpdatePrompt(result: noneResult, dismissedVersionCode: null),
        isFalse,
      );
      expect(
        shouldShowAppUpdatePrompt(
          result: optionalResult,
          dismissedVersionCode: null,
        ),
        isTrue,
      );
      expect(
        shouldShowAppUpdatePrompt(
          result: optionalResult,
          dismissedVersionCode: 2,
        ),
        isFalse,
      );
      expect(
        shouldShowAppUpdatePrompt(
          result: optionalResult,
          dismissedVersionCode: 1,
        ),
        isTrue,
      );
      expect(
        shouldShowAppUpdatePrompt(
          result: mandatoryResult,
          dismissedVersionCode: 2,
        ),
        isTrue,
      );
    });

    test('persists deferred versionCode in SharedPreferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const SharedPreferencesAppUpdateDismissalStore store =
          SharedPreferencesAppUpdateDismissalStore();

      expect(await store.getDismissedVersionCode(), isNull);
      await store.setDismissedVersionCode(5);
      expect(await store.getDismissedVersionCode(), 5);
    });
  });
}
