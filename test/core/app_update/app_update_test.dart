import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ateno/core/app_update/app_update.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String _validSha =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

Map<String, dynamic> _validManifestJson({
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
  String? tagName,
  int? sizeBytes,
  bool prerelease = false,
  DateTime? publishedAt,
  bool hasExplicitVersionCode = true,
}) => AppUpdateManifest(
  versionCode: versionCode,
  versionName: versionName,
  apkUrl: Uri.parse(apkUrl),
  sha256: sha256,
  mandatory: mandatory,
  minSupportedVersionCode: minSupportedVersionCode,
  releaseNotes: releaseNotes,
  tagName: tagName,
  sizeBytes: sizeBytes,
  prerelease: prerelease,
  publishedAt: publishedAt,
  hasExplicitVersionCode: hasExplicitVersionCode,
);

class _FakePlatform extends AppUpdatePlatform {
  _FakePlatform({
    this.installed = 1,
    this.installedVersionName = '1.0.0',
    this.installedCertSha,
    this.archiveInfo,
    this.directoryPath = '',
    this.canInstall = true,
  });

  int installed;
  final String installedVersionName;
  String get versionName => installedVersionName;
  final String packageName = 'com.ateno.app';
  String? installedCertSha;
  ApkArchiveInfo? archiveInfo;
  String directoryPath;
  bool canInstall;
  int settingsOpened = 0;
  final List<File> installedApks = <File>[];

  @override
  Future<int> installedVersionCode() async => installed;

  @override
  Future<InstalledAppInfo> installedAppInfo() async => InstalledAppInfo(
    packageName: packageName,
    versionName: versionName,
    versionCode: installed,
    signingCertSha256: installedCertSha,
  );

  @override
  Future<ApkArchiveInfo?> inspectApkArchive(File apk) async => archiveInfo;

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

String _sampleReleasesPayload() => jsonEncode(<Map<String, dynamic>>[
  <String, dynamic>{
    'tag_name': 'v1.0.0-master.draft99',
    'prerelease': true,
    'draft': true,
    'published_at': '2026-12-25T15:00:00Z',
    'body': 'Draft release should be ignored',
    'assets': <Map<String, dynamic>>[
      <String, dynamic>{
        'name': 'ateno-master-draft99-debug.apk',
        'size': 165000000,
        'digest': 'sha256:$_validSha',
        'browser_download_url':
            'https://github.com/Diluc27/classmate/releases/download/draft/ateno.apk',
      },
    ],
  },
  <String, dynamic>{
    'tag_name': 'v1.0.0-master.ae1ba64',
    'prerelease': true,
    'draft': false,
    'published_at': '2026-12-25T13:39:33Z',
    'body': 'PR #24 defect fixes',
    'assets': <Map<String, dynamic>>[
      <String, dynamic>{
        'name': 'notes.txt',
        'size': 100,
        'digest': null,
        'browser_download_url':
            'https://github.com/Diluc27/classmate/releases/download/ae1ba64/notes.txt',
      },
      <String, dynamic>{
        'name': 'ateno-master-ae1ba64-debug.apk',
        'size': 165177047,
        'digest':
            'sha256:49d2ae52aae24f341a45b2f031511dcfede677c7490e68d9c7b679622d5ce82b',
        'browser_download_url':
            'https://github.com/Diluc27/classmate/releases/download/v1.0.0-master.ae1ba64/ateno-master-ae1ba64-debug.apk',
      },
    ],
  },
  <String, dynamic>{
    'tag_name': 'v1.0.0-master.fc865f1',
    'prerelease': true,
    'draft': false,
    'published_at': '2026-12-25T10:44:32Z',
    'body': 'PR #22 + #23',
    'assets': <Map<String, dynamic>>[
      <String, dynamic>{
        'name': 'ateno-master-fc865f1-debug.apk',
        'size': 165165699,
        'digest':
            'sha256:80bf3e6ea8aff16c08589068968988bdf400e71549dae3339ddd7f429f749ba3',
        'browser_download_url':
            'https://github.com/Diluc27/classmate/releases/download/v1.0.0-master.fc865f1/ateno-master-fc865f1-debug.apk',
      },
    ],
  },
  <String, dynamic>{
    'tag_name': 'v1.0.0',
    'prerelease': false,
    'draft': false,
    'published_at': '2026-11-27T11:55:28Z',
    'body': 'Initial stable release',
    'assets': <Map<String, dynamic>>[
      <String, dynamic>{
        'name': 'app-release.apk',
        'size': 64788513,
        'digest':
            'sha256:2ea03defabac20ea9167437a85234a689b6c7003f54ac08c590f9c08b5ce7b88',
        'browser_download_url':
            'https://github.com/Diluc27/classmate/releases/download/v1.0.0/app-release.apk',
      },
    ],
  },
]);

void main() {
  group('AppVersion and release comparison policy', () {
    test('parses semver, prerelease master commit, and +build tags', () {
      final AppVersion? master = AppVersion.tryParse('v1.0.0-master.ae1ba64');
      expect(master, isNotNull);
      expect(master!.major, 1);
      expect(master.minor, 0);
      expect(master.patch, 0);
      expect(master.prerelease, 'master.ae1ba64');
      expect(master.masterCommit, 'ae1ba64');
      expect(master.buildNumber, isNull);
      expect(master.isPrerelease, isTrue);

      final AppVersion? bumped = AppVersion.tryParse('v1.0.1+2');
      expect(bumped, isNotNull);
      expect(bumped!.major, 1);
      expect(bumped.minor, 0);
      expect(bumped.patch, 1);
      expect(bumped.buildNumber, 2);
      expect(bumped.isPrerelease, isFalse);
    });

    test('version comparison matrix blocks downgrades and detects newer builds', () {
      const InstalledAppInfo plainV1 = InstalledAppInfo(
        packageName: 'com.ateno.app',
        versionName: '1.0.0',
        versionCode: 1,
      );
      const InstalledAppInfo installedFc = InstalledAppInfo(
        packageName: 'com.ateno.app',
        versionName: '1.0.0',
        versionCode: 1,
        buildCommit: 'fc865f1',
      );
      const InstalledAppInfo installedAe = InstalledAppInfo(
        packageName: 'com.ateno.app',
        versionName: '1.0.0',
        versionCode: 1,
        buildCommit: 'ae1ba64',
      );
      const InstalledAppInfo installedV101 = InstalledAppInfo(
        packageName: 'com.ateno.app',
        versionName: '1.0.1',
        versionCode: 2,
      );

      final AppUpdateManifest masterAe = _manifest(
        versionCode: 1,
        versionName: '1.0.0-master.ae1ba64',
        tagName: 'v1.0.0-master.ae1ba64',
        prerelease: true,
        publishedAt: DateTime.utc(2026, 12, 25, 13, 39, 33),
        hasExplicitVersionCode: false,
      );
      final AppUpdateManifest semverBump = _manifest(
        versionCode: 2,
        versionName: '1.0.1',
        tagName: 'v1.0.1+2',
        hasExplicitVersionCode: true,
      );

      // Build commit fc865f1 detects master ae1ba64 as newer; ae1ba64 sees up to date.
      expect(
        isUpdateCandidateNewer(installed: installedFc, candidate: masterAe),
        isTrue,
      );
      expect(
        isUpdateCandidateNewer(installed: installedAe, candidate: masterAe),
        isFalse,
      );

      // Plain 1.0.0+1 without commit metadata avoids looping on same-semver master builds,
      // while detecting any versionCode/SemVer bump cleanly.
      expect(
        isUpdateCandidateNewer(installed: plainV1, candidate: masterAe),
        isFalse,
      );
      expect(
        isUpdateCandidateNewer(installed: plainV1, candidate: semverBump),
        isTrue,
      );

      // Installed 1.0.1+2 never downgrades to v1.0.0-master.ae1ba64 or same build.
      expect(
        isUpdateCandidateNewer(installed: installedV101, candidate: masterAe),
        isFalse,
      );
      expect(
        isUpdateCandidateNewer(installed: installedV101, candidate: semverBump),
        isFalse,
      );

      // Exact lastInstalledTag suppresses duplicate re-offer.
      expect(
        isUpdateCandidateNewer(
          installed: installedFc.copyWith(
            lastInstalledTag: 'v1.0.0-master.ae1ba64',
          ),
          candidate: masterAe,
        ),
        isFalse,
      );
    });
  });

  group('GitHub Releases & custom manifest parsing', () {
    test(
      'parses Diluc27/classmate releases with prerelease channel filter',
      () {
        final List<AppUpdateManifest> withPre = parseUpdateReleasesPayload(
          _sampleReleasesPayload(),
          includePrereleases: true,
        );
        expect(withPre.map((e) => e.tagName), <String>[
          'v1.0.0-master.ae1ba64',
          'v1.0.0-master.fc865f1',
          'v1.0.0',
        ]);
        expect(withPre.first.sizeBytes, 165177047);
        expect(
          withPre.first.sha256,
          '49d2ae52aae24f341a45b2f031511dcfede677c7490e68d9c7b679622d5ce82b',
        );
        expect(withPre.first.prerelease, isTrue);

        final List<AppUpdateManifest> stableOnly = parseUpdateReleasesPayload(
          _sampleReleasesPayload(),
          includePrereleases: false,
        );
        expect(stableOnly.map((e) => e.tagName), <String>['v1.0.0']);
        expect(stableOnly.single.sizeBytes, 64788513);
      },
    );

    test(
      'hydrates optional update.json manifest asset on GitHub release',
      () async {
        final List<Uri> fetched = <Uri>[];
        final String releaseWithManifest = jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'tag_name': 'v1.0.1',
            'prerelease': false,
            'draft': false,
            'published_at': '2026-12-26T00:00:00Z',
            'assets': <Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'ateno-v1.0.1.apk',
                'size': 500,
                'digest': 'sha256:$_validSha',
                'browser_download_url': 'https://example.com/ateno-v1.0.1.apk',
              },
              <String, dynamic>{
                'name': 'update.json',
                'size': 200,
                'browser_download_url': 'https://example.com/update.json',
              },
            ],
          },
        ]);
        final String updateJson = jsonEncode(<String, dynamic>{
          'versionCode': 5,
          'versionName': '1.0.1',
          'apkUrl': 'https://example.com/ateno-v1.0.1.apk',
          'sha256': _validSha,
          'mandatory': true,
          'releaseNotes': 'From update.json manifest',
        });

        final AppUpdateService service = AppUpdateService(
          fetcher: (Uri uri) async {
            fetched.add(uri);
            if (uri.path.endsWith('update.json')) return updateJson;
            return releaseWithManifest;
          },
          byteFetcher:
              (
                Uri uri, {
                int resumeFromBytes = 0,
                AppUpdateCancelToken? cancelToken,
              }) async => const AppUpdateDownloadStream(
                stream: Stream<List<int>>.empty(),
                isResumed: false,
              ),
          platform: _FakePlatform(installed: 1),
        );

        final AppUpdateCheckResult result = await service.check(
          Uri.parse('https://api.github.com/repos/Diluc27/classmate/releases'),
        );
        expect(fetched, hasLength(2));
        expect(result.decision, AppUpdateDecision.mandatory);
        expect(result.manifest?.versionCode, 5);
        expect(result.manifest?.releaseNotes, 'From update.json manifest');
      },
    );

    test('parses legacy custom manifest and enforces HTTPS / local HTTP', () {
      final AppUpdateManifest manifest = parseAppUpdateManifest(
        jsonEncode(
          _validManifestJson(
            overrides: <String, dynamic>{
              'sha256': _validSha.toUpperCase(),
              'mandatory': true,
              'minSupportedVersionCode': 2,
              'releaseNotes': '  Fixes.  ',
            },
          ),
        ),
      );
      expect(manifest.versionCode, 2);
      expect(manifest.sha256, _validSha);
      expect(manifest.mandatory, isTrue);

      for (final String url in <String>[
        'http://example.com/ateno.apk',
        'ftp://example.com/ateno.apk',
      ]) {
        expect(
          () => AppUpdateManifest.fromJson(
            _validManifestJson(overrides: <String, dynamic>{'apkUrl': url}),
          ),
          throwsA(isA<AppUpdateException>()),
        );
      }
    });
  });

  group('AppUpdateConfig', () {
    test('defaults to public GitHub Releases API with no tokens', () {
      final AppUpdateConfig config = AppUpdateConfig.fromEnvironment(
        values: const <String, String>{},
      );
      expect(config.enabled, isTrue);
      expect(config.isCustomEndpoint, isFalse);
      expect(config.endpointUrl.toString(), defaultGitHubReleasesUrl);
    });

    test('accepts custom HTTPS/local URL and ATENO_BUILD_COMMIT', () {
      final AppUpdateConfig config = AppUpdateConfig.fromEnvironment(
        values: const <String, String>{
          'ATENO_UPDATE_MANIFEST_URL': 'http://10.0.2.2:8000/releases.json',
          'ATENO_BUILD_COMMIT': 'FC865F1',
          'ATENO_BUILD_TIME': '2026-12-25T10:44:32Z',
        },
      );
      expect(config.isCustomEndpoint, isTrue);
      expect(config.endpointUrl.host, '10.0.2.2');
      expect(config.buildCommit, 'fc865f1');
      expect(config.buildTime, DateTime.utc(2026, 12, 25, 10, 44, 32));
    });
  });

  group(
    'AppUpdateService download, resume, cancel, SHA-256 & archive verify',
    () {
      test(
        'downloads, tracks progress, resumes partial, and verifies SHA-256',
        () async {
          final Directory directory = await _tempDirectory();
          final List<int> payload = utf8.encode('simulated-valid-apk-payload');
          final String digest = sha256.convert(payload).toString();
          final File partial = File(
            '${directory.path}${Platform.pathSeparator}ateno-v1.0.1_2.apk.part',
          );
          await partial.writeAsBytes(payload.sublist(0, 9));

          int? requestedResumeFrom;
          final AppUpdateService service = AppUpdateService(
            fetcher: (Uri uri) async => '',
            byteFetcher:
                (
                  Uri uri, {
                  int resumeFromBytes = 0,
                  AppUpdateCancelToken? cancelToken,
                }) async {
                  requestedResumeFrom = resumeFromBytes;
                  return AppUpdateDownloadStream(
                    stream: Stream<List<int>>.fromIterable(<List<int>>[
                      payload.sublist(resumeFromBytes),
                    ]),
                    isResumed: true,
                    totalBytes: payload.length,
                  );
                },
            platform: _FakePlatform(
              installed: 1,
              directoryPath: directory.path,
              installedCertSha: 'aaaa',
              archiveInfo: const ApkArchiveInfo(
                packageName: 'com.ateno.app',
                versionName: '1.0.1',
                versionCode: 2,
                signingCertSha256: 'aaaa',
              ),
            ),
          );

          final List<int> seenReceived = <int>[];
          final File apk = await service.downloadAndVerify(
            manifest: _manifest(
              versionCode: 2,
              versionName: '1.0.1',
              tagName: 'v1.0.1+2',
              sha256: digest,
              sizeBytes: payload.length,
            ),
            onProgress: (int r, int? t) => seenReceived.add(r),
          );

          expect(requestedResumeFrom, 9);
          expect(seenReceived, <int>[payload.length]);
          expect(await apk.readAsBytes(), payload);
          expect(partial.existsSync(), isFalse);
        },
      );

      test('deletes corrupted download on SHA-256 mismatch', () async {
        final Directory directory = await _tempDirectory();
        final List<int> payload = utf8.encode('corrupt apk bytes');
        final AppUpdateService service = AppUpdateService(
          fetcher: (Uri uri) async => '',
          byteFetcher:
              (
                Uri uri, {
                int resumeFromBytes = 0,
                AppUpdateCancelToken? cancelToken,
              }) async => AppUpdateDownloadStream(
                stream: Stream<List<int>>.fromIterable(<List<int>>[payload]),
                isResumed: false,
                totalBytes: payload.length,
              ),
          platform: _FakePlatform(installed: 1, directoryPath: directory.path),
        );

        await expectLater(
          service.downloadAndVerify(
            manifest: _manifest(
              versionCode: 2,
              sha256: _validSha,
              sizeBytes: payload.length,
            ),
          ),
          throwsA(
            isA<AppUpdateException>().having(
              (e) => e.message,
              'message',
              contains('SHA-256'),
            ),
          ),
        );
        expect(directory.listSync(), isEmpty);
      });

      test(
        'deletes truncated download when byte count mismatches expected size',
        () async {
          final Directory directory = await _tempDirectory();
          final List<int> chunk = utf8.encode('short');
          final String digest = sha256.convert(chunk).toString();
          final AppUpdateService service = AppUpdateService(
            fetcher: (Uri uri) async => '',
            byteFetcher:
                (
                  Uri uri, {
                  int resumeFromBytes = 0,
                  AppUpdateCancelToken? cancelToken,
                }) async => AppUpdateDownloadStream(
                  stream: Stream<List<int>>.fromIterable(<List<int>>[chunk]),
                  isResumed: false,
                  totalBytes: 100,
                ),
            platform: _FakePlatform(
              installed: 1,
              directoryPath: directory.path,
            ),
          );

          await expectLater(
            service.downloadAndVerify(
              manifest: _manifest(
                versionCode: 2,
                sha256: digest,
                sizeBytes: 100,
              ),
            ),
            throwsA(
              isA<AppUpdateException>().having(
                (e) => e.message,
                'message',
                contains('incomplete'),
              ),
            ),
          );
          expect(directory.listSync(), isEmpty);
        },
      );

      test(
        'rejects missing SHA-256 and archive signature/package mismatch',
        () async {
          final Directory directory = await _tempDirectory();
          final List<int> payload = utf8.encode('valid-bytes');
          final String digest = sha256.convert(payload).toString();

          final AppUpdateService missingHash = AppUpdateService(
            fetcher: (Uri uri) async => '',
            byteFetcher:
                (
                  Uri uri, {
                  int resumeFromBytes = 0,
                  AppUpdateCancelToken? cancelToken,
                }) async => throw StateError('must not fetch'),
            platform: _FakePlatform(
              installed: 1,
              directoryPath: directory.path,
            ),
          );
          await expectLater(
            missingHash.downloadAndVerify(
              manifest: _manifest(versionCode: 2, sha256: ''),
            ),
            throwsA(isA<AppUpdateException>()),
          );

          final AppUpdateService wrongSig = AppUpdateService(
            fetcher: (Uri uri) async => '',
            byteFetcher:
                (
                  Uri uri, {
                  int resumeFromBytes = 0,
                  AppUpdateCancelToken? cancelToken,
                }) async => AppUpdateDownloadStream(
                  stream: Stream<List<int>>.fromIterable(<List<int>>[payload]),
                  isResumed: false,
                  totalBytes: payload.length,
                ),
            platform: _FakePlatform(
              installed: 1,
              directoryPath: directory.path,
              installedCertSha: '1111',
              archiveInfo: const ApkArchiveInfo(
                packageName: 'com.ateno.app',
                versionName: '1.0.1',
                versionCode: 2,
                signingCertSha256: '2222',
              ),
            ),
          );
          await expectLater(
            wrongSig.downloadAndVerify(
              manifest: _manifest(
                versionCode: 2,
                sha256: digest,
                sizeBytes: payload.length,
              ),
            ),
            throwsA(
              isA<AppUpdateException>().having(
                (e) => e.message,
                'message',
                contains('signature'),
              ),
            ),
          );
          expect(directory.listSync(), isEmpty);
        },
      );

      test(
        'supports cancellation without throwing AppUpdateException',
        () async {
          final Directory directory = await _tempDirectory();
          final AppUpdateCancelToken token = AppUpdateCancelToken();
          final StreamController<List<int>> controller =
              StreamController<List<int>>();

          final AppUpdateService service = AppUpdateService(
            fetcher: (Uri uri) async => '',
            byteFetcher:
                (
                  Uri uri, {
                  int resumeFromBytes = 0,
                  AppUpdateCancelToken? cancelToken,
                }) async => AppUpdateDownloadStream(
                  stream: controller.stream,
                  isResumed: false,
                  totalBytes: 100,
                ),
            platform: _FakePlatform(
              installed: 1,
              directoryPath: directory.path,
            ),
          );

          final Future<File> future = service.downloadAndVerify(
            manifest: _manifest(
              versionCode: 2,
              sha256: _validSha,
              sizeBytes: 100,
            ),
            cancelToken: token,
          );
          controller.add(<int>[1, 2, 3]);
          await Future<void>.delayed(Duration.zero);
          token.cancel();
          await controller.close();

          await expectLater(
            future,
            throwsA(isA<AppUpdateCancelledException>()),
          );
        },
      );
    },
  );

  group('AndroidAppUpdatePlatform', () {
    test(
      'maps MethodChannel calls including getInstalledAppInfo & inspectApkArchive',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        const MethodChannel channel = MethodChannel('com.ateno.app/app_update');
        final List<String> calls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (MethodCall call) async {
              calls.add(call.method);
              return switch (call.method) {
                'getInstalledVersionCode' => 7,
                'getInstalledAppInfo' => <String, Object?>{
                  'packageName': 'com.ateno.app',
                  'versionName': '1.0.1',
                  'versionCode': 7,
                  'signingCertSha256': 'ABCD',
                },
                'inspectApkArchive' => <String, Object?>{
                  'packageName': 'com.ateno.app',
                  'versionName': '1.0.2',
                  'versionCode': 8,
                  'signingCertSha256': 'ABCD',
                },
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
        final InstalledAppInfo info = await platform.installedAppInfo();
        expect(info.versionName, '1.0.1');
        expect(info.versionCode, 7);
        expect(info.signingCertSha256, 'abcd');

        final ApkArchiveInfo? archive = await platform.inspectApkArchive(
          File('/data/cache/updates/ateno-2.apk'),
        );
        expect(archive?.versionCode, 8);
        expect(archive?.signingCertSha256, 'abcd');

        expect(await platform.installedVersionCode(), 7);
        expect(await platform.downloadDirectoryPath(), '/data/cache/updates');
        expect(await platform.canRequestPackageInstalls(), isTrue);
        await platform.openInstallPermissionSettings();
        expect(
          await platform.installApk(File('/data/cache/updates/ateno-2.apk')),
          AppUpdateInstallResult.installLaunched,
        );

        final _FakePlatform blockedPlatform = _FakePlatform(canInstall: false);
        final AppUpdateService blockedService = AppUpdateService(
          fetcher: (Uri uri) async => '',
          byteFetcher:
              (
                Uri uri, {
                int resumeFromBytes = 0,
                AppUpdateCancelToken? cancelToken,
              }) async => const AppUpdateDownloadStream(
                stream: Stream<List<int>>.empty(),
                isResumed: false,
              ),
          platform: blockedPlatform,
        );
        expect(
          await blockedService.install(File('ateno-2.apk')),
          AppUpdateInstallResult.permissionRequired,
        );
        expect(blockedPlatform.installedApks, isEmpty);
      },
    );

    test('BackgroundDownloadState.fromMap parses wire statuses cleanly', () {
      final BackgroundDownloadState downloading =
          BackgroundDownloadState.fromMap(<Object?, Object?>{
            'status': 'downloading',
            'url': 'https://example.com/ateno.apk',
            'destinationPath': '/data/cache/updates/ateno.apk',
            'expectedSha256': 'ABCD',
            'displayVersion': 'v1.0.3+4',
            'tagName': 'v1.0.3-pr25-pr26.1234567',
            'receivedBytes': 512,
            'totalBytes': 1024,
            'updatedAtMs': 999,
          });
      expect(downloading.status, BackgroundDownloadStatus.downloading);
      expect(downloading.expectedSha256, 'abcd');
      expect(downloading.receivedBytes, 512);
      expect(downloading.totalBytes, 1024);

      final BackgroundDownloadState completed = BackgroundDownloadState.fromMap(
        <Object?, Object?>{
          'status': 'completed',
          'destinationPath': '/data/cache/updates/ateno.apk',
        },
      );
      expect(completed.status, BackgroundDownloadStatus.completed);

      final BackgroundDownloadState unknown = BackgroundDownloadState.fromMap(
        <Object?, Object?>{'status': 'unexpected'},
      );
      expect(unknown.status, BackgroundDownloadStatus.idle);
    });

    test(
      '1.0.6-beta.1+7 detects and hydrates 1.0.7-beta.1+8 from GitHub releases',
      () async {
        const String tag = 'v1.0.7-beta.1.abcdef1';
        const String apkName = 'ateno-1.0.7-beta.1.abcdef1-debug.apk';
        const String apkUrl =
            'https://github.com/Diluc27/classmate/releases/download/$tag/$apkName';
        const String manifestUrl =
            'https://github.com/Diluc27/classmate/releases/download/$tag/manifest.json';
        final String releases = jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'tag_name': tag,
            'prerelease': true,
            'draft': false,
            'published_at': '2026-12-27T00:00:00Z',
            'body':
                "## What's new\n- Obsidian-style navigation and Settings\n- Faster update checks",
            'assets': <Map<String, dynamic>>[
              <String, dynamic>{
                'name': apkName,
                'size': 165000000,
                'digest': 'sha256:$_validSha',
                'browser_download_url': apkUrl,
              },
              <String, dynamic>{
                'name': 'manifest.json',
                'size': 400,
                'browser_download_url': manifestUrl,
              },
            ],
          },
        ]);
        final String manifest = jsonEncode(<String, dynamic>{
          'versionCode': 8,
          'versionName': '1.0.7-beta.1',
          'tagName': tag,
          'apkUrl': apkUrl,
          'sha256': _validSha,
          'sizeBytes': 165000000,
          'mandatory': false,
          'minSupportedVersionCode': 1,
          'releaseNotes':
              "## What's new\n- Obsidian-style navigation and Settings\n- Faster update checks",
        });
        final List<Uri> fetched = <Uri>[];
        final AppUpdateService service = AppUpdateService(
          fetcher: (Uri uri) async {
            fetched.add(uri);
            return uri.path.endsWith('manifest.json') ? manifest : releases;
          },
          byteFetcher:
              (
                Uri uri, {
                int resumeFromBytes = 0,
                AppUpdateCancelToken? cancelToken,
              }) async => const AppUpdateDownloadStream(
                stream: Stream<List<int>>.empty(),
                isResumed: false,
              ),
          platform: _FakePlatform(
            installed: 7,
            installedVersionName: '1.0.6-beta.1',
          ),
        );

        final AppUpdateCheckResult result = await service.check(
          Uri.parse(defaultGitHubReleasesUrl),
        );
        expect(result.decision, AppUpdateDecision.optional);
        expect(result.installed.versionCode, 7);
        expect(result.manifest?.versionCode, 8);
        expect(result.manifest?.versionName, '1.0.7-beta.1');
        expect(result.manifest?.tagName, tag);
        expect(result.manifest?.sha256, _validSha);
        expect(result.manifest?.sizeBytes, 165000000);
        expect(fetched, hasLength(2));
        expect(
          sanitizeUpdateReleaseNotes(result.manifest?.releaseNotes),
          contains('Obsidian-style navigation and Settings'),
        );

        // Disabling prereleases filters out the beta release cleanly.
        final AppUpdateCheckResult stableOnly = await service.check(
          Uri.parse(defaultGitHubReleasesUrl),
          includePrereleases: false,
        );
        expect(stableOnly.decision, AppUpdateDecision.none);

        // Already running 1.0.7-beta.1+8 (even with only release metadata)
        // does not self-offer the same release.
        final AppUpdateManifest candidate = result.manifest!;
        expect(
          isUpdateCandidateNewer(
            installed: const InstalledAppInfo(
              packageName: 'com.ateno.app',
              versionName: '1.0.7-beta.1',
              versionCode: 8,
            ),
            candidate: candidate,
          ),
          isFalse,
        );
        expect(
          decideAppUpdate(
            installedVersionCode: 8,
            manifest: candidate,
            installedInfo: const InstalledAppInfo(
              packageName: 'com.ateno.app',
              versionName: '1.0.7-beta.1',
              versionCode: 8,
            ),
          ),
          AppUpdateDecision.none,
        );
      },
    );

    test(
      'API-only 1.0.7 prerelease candidate still qualifies over 1.0.6-beta.1+7',
      () {
        final List<AppUpdateManifest> parsed = parseUpdateReleasesPayload(
          jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'tag_name': 'v1.0.7-beta.1.abcdef1',
              'prerelease': true,
              'draft': false,
              'assets': <Map<String, dynamic>>[
                <String, dynamic>{
                  'name': 'ateno-1.0.7-beta.1.abcdef1-debug.apk',
                  'size': 165000000,
                  'digest': 'sha256:$_validSha',
                  'browser_download_url': 'https://example.com/ateno.apk',
                },
              ],
            },
          ]),
          includePrereleases: true,
        );
        expect(parsed, hasLength(1));
        final AppUpdateManifest candidate = parsed.single;
        expect(candidate.hasExplicitVersionCode, isFalse);
        expect(
          decideAppUpdate(
            installedVersionCode: 7,
            manifest: candidate,
            installedInfo: const InstalledAppInfo(
              packageName: 'com.ateno.app',
              versionName: '1.0.6-beta.1',
              versionCode: 7,
            ),
          ),
          AppUpdateDecision.optional,
        );
      },
    );

    test(
      'sanitizeUpdateReleaseNotes extracts What\'s new and strips metadata',
      () {
        const String rawNotes = '''
## What's new
- **Aligned Plus Menu:** cleaner pill stack for quick actions
- Improved [update flow](https://example.com) and animations

---
Phone-test prerelease build **v1.0.4+5** (`0ab5af4`)
- **APK:** `ateno.apk` (`186 MB`)
- **Signing:** Android Debug certificate
''';
        final String summary = sanitizeUpdateReleaseNotes(rawNotes);
        expect(
          summary,
          '• Aligned Plus Menu: cleaner pill stack for quick actions\n'
          '• Improved update flow and animations',
        );
        expect(summary, isNot(contains('prerelease')));
        expect(summary, isNot(contains('**')));
        expect(summary, isNot(contains('https://')));

        expect(sanitizeUpdateReleaseNotes(null), defaultUpdateWhatsNewFallback);
        expect(
          sanitizeUpdateReleaseNotes('   \n---\n '),
          defaultUpdateWhatsNewFallback,
        );
        expect(
          sanitizeUpdateReleaseNotes(
            'APK: test.apk\nSHA-256: abc\nAll PRs remain open',
          ),
          defaultUpdateWhatsNewFallback,
        );

        final String long = sanitizeUpdateReleaseNotes(
          'Update ' * 80,
          maxLength: 60,
        );
        expect(long.length, lessThanOrEqualTo(60));
        expect(long, endsWith('…'));
      },
    );
  });
}
