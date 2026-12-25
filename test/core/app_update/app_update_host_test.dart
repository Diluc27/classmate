import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ateno/core/app_update/app_update.dart';
import 'package:ateno/core/app_update/app_update_host.dart';
import 'package:ateno/features/settings/settings_screen.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _validSha =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

String _manifestJson({
  int versionCode = 2,
  String versionName = '1.0.1',
  bool mandatory = false,
  int? minSupportedVersionCode,
  int sizeBytes = 10485760,
  String? releaseNotes = 'Bug fixes and speed-ups.',
}) => jsonEncode(<String, dynamic>{
  'versionCode': versionCode,
  'versionName': versionName,
  'tagName': 'v$versionName+$versionCode',
  'apkUrl': 'https://example.com/ateno-$versionName.apk',
  'sha256': _validSha,
  'sizeBytes': sizeBytes,
  'prerelease': true,
  'mandatory': mandatory,
  'minSupportedVersionCode': ?minSupportedVersionCode,
  'releaseNotes': ?releaseNotes,
});

class _FakePlatform implements AppUpdatePlatform {
  _FakePlatform({this.installed = 1, this.canInstall = true});

  int installed;
  bool canInstall;
  int settingsOpened = 0;
  final List<File> installedApks = <File>[];

  @override
  Future<int> installedVersionCode() async => installed;

  @override
  Future<InstalledAppInfo> installedAppInfo() async => InstalledAppInfo(
    packageName: 'com.ateno.app',
    versionName: installed == 1 ? '1.0.0' : '1.0.1',
    versionCode: installed,
  );

  @override
  Future<ApkArchiveInfo?> inspectApkArchive(File apk) async => null;

  @override
  Future<String> downloadDirectoryPath() async => 'unused';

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

Future<AppUpdateDownloadStream> _unusedByteFetcher(
  Uri uri, {
  int resumeFromBytes = 0,
  AppUpdateCancelToken? cancelToken,
}) async => const AppUpdateDownloadStream(
  stream: Stream<List<int>>.empty(),
  isResumed: false,
);

class _TestUpdateService extends AppUpdateService {
  // ignore: use_super_parameters
  _TestUpdateService({
    required _FakePlatform platform,
    required AppUpdateFetcher fetcher,
    this.onDownload,
  }) : super(
         fetcher: fetcher,
         byteFetcher: _unusedByteFetcher,
         platform: platform,
       );

  Future<File> Function(
    AppUpdateProgress? onProgress,
    AppUpdateCancelToken? cancelToken,
  )?
  onDownload;

  @override
  Future<File> downloadAndVerify({
    required AppUpdateManifest manifest,
    InstalledAppInfo? installedInfo,
    AppUpdateProgress? onProgress,
    AppUpdateCancelToken? cancelToken,
  }) {
    final handler = onDownload;
    if (handler == null) {
      onProgress?.call(1024, 1024);
      return Future<File>.value(File('ateno-${manifest.versionCode}.apk'));
    }
    return handler(onProgress, cancelToken);
  }
}

Future<File> _instantDownload(
  AppUpdateProgress? onProgress,
  AppUpdateCancelToken? cancelToken,
) async {
  onProgress?.call(1024, 1024);
  return File('ateno-2.apk');
}

final AppUpdateConfig _testConfig = AppUpdateConfig(
  endpointUrl: Uri.parse('https://example.com/releases.json'),
  isCustomEndpoint: true,
);

Future<void> _pumpHost(
  WidgetTester tester, {
  required AppUpdateConfig config,
  required AppUpdateService service,
  Widget? child,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        appUpdateConfigProvider.overrideWithValue(config),
        appUpdateServiceProvider.overrideWithValue(service),
      ],
      child: MaterialApp(
        home: AppUpdateHost(
          child: child ?? const Scaffold(body: Center(child: Text('Home'))),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('AppUpdateHost & AppUpdateDialog', () {
    testWidgets('shows version, size, prerelease badge, notes, and defers', (
      WidgetTester tester,
    ) async {
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async => _manifestJson(),
      );

      await _pumpHost(tester, config: _testConfig, service: service);

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('v1.0.1+2'), findsOneWidget);
      expect(find.text('· 10.0 MB'), findsOneWidget);
      expect(find.text('Prerelease'), findsOneWidget);
      expect(find.text('Bug fixes and speed-ups.'), findsOneWidget);

      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsNothing);
    });

    testWidgets('throttle skips repeated auto-check within 12h window', (
      WidgetTester tester,
    ) async {
      var calls = 0;
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async {
          calls += 1;
          return _manifestJson();
        },
      );
      await AppUpdatePreferences.setLastCheckTime(
        DateTime.now().toUtc().subtract(const Duration(hours: 1)),
      );

      await _pumpHost(tester, config: _testConfig, service: service);
      expect(calls, 0);
      expect(find.text('Update available'), findsNothing);
    });

    testWidgets('mandatory update cannot be dismissed', (
      WidgetTester tester,
    ) async {
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async => _manifestJson(mandatory: true),
      );

      await _pumpHost(tester, config: _testConfig, service: service);
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Later'), findsNothing);

      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('Update required'), findsOneWidget);
    });

    testWidgets('download progress can be canceled cleanly', (
      WidgetTester tester,
    ) async {
      final Completer<File> gate = Completer<File>();
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async => _manifestJson(),
        onDownload: (onProgress, cancelToken) {
          onProgress?.call(512, 1024);
          cancelToken?.addListener(() {
            if (!gate.isCompleted) {
              gate.completeError(const AppUpdateCancelledException());
            }
          });
          return gate.future;
        },
      );

      await _pumpHost(tester, config: _testConfig, service: service);
      await tester.tap(find.text('Update now'));
      await tester.pump();

      expect(find.textContaining('50%'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Update now'), findsOneWidget);
    });

    testWidgets(
      'permission denied auto-launches installer on resume when granted',
      (WidgetTester tester) async {
        final _FakePlatform platform = _FakePlatform(
          installed: 1,
          canInstall: false,
        );
        final _TestUpdateService service = _TestUpdateService(
          platform: platform,
          fetcher: (Uri uri) async => _manifestJson(),
          onDownload: _instantDownload,
        );

        await _pumpHost(tester, config: _testConfig, service: service);
        await tester.tap(find.text('Update now'));
        await tester.pumpAndSettle();

        expect(find.text('Open settings'), findsOneWidget);
        await tester.tap(find.text('Open settings'));
        await tester.pump();
        expect(platform.settingsOpened, 1);

        platform.canInstall = true;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(platform.installedApks, hasLength(1));
        expect(
          find.textContaining('Confirm the Android installer prompt'),
          findsOneWidget,
        );

        // Returning from system installer with same versionCode shows canceled state.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Installation was canceled or did not complete.'),
          findsOneWidget,
        );
        expect(find.text('Install again'), findsOneWidget);
      },
    );

    testWidgets('error state shows Retry and succeeds on retry', (
      WidgetTester tester,
    ) async {
      final _FakePlatform platform = _FakePlatform(installed: 1);
      var attempts = 0;
      final _TestUpdateService service = _TestUpdateService(
        platform: platform,
        fetcher: (Uri uri) async => _manifestJson(),
        onDownload: (onProgress, cancelToken) async {
          attempts += 1;
          if (attempts == 1) {
            throw const AppUpdateException(
              'Downloaded APK failed SHA-256 verification.',
            );
          }
          return _instantDownload(onProgress, cancelToken);
        },
      );

      await _pumpHost(tester, config: _testConfig, service: service);
      await tester.tap(find.text('Update now'));
      await tester.pumpAndSettle();

      expect(
        find.text('Downloaded APK failed SHA-256 verification.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(platform.installedApks, hasLength(1));
    });

    testWidgets(
      'Settings manual Check for updates shows up-to-date and toggles prereleases',
      (WidgetTester tester) async {
        bool fetchCalled = false;
        final _FakePlatform platform = _FakePlatform(installed: 2);
        await AppUpdatePreferences.setLastCheckTime(DateTime.now().toUtc());

        await tester.binding.setSurfaceSize(const Size(411, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              appUpdateConfigProvider.overrideWithValue(_testConfig),
              appUpdateServiceProvider.overrideWithValue(
                _TestUpdateService(
                  platform: platform,
                  fetcher: (Uri uri) async {
                    fetchCalled = true;
                    return _manifestJson(versionCode: 2);
                  },
                ),
              ),
            ],
            child: const MaterialApp(
              home: AppUpdateHost(child: SettingsScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Check for updates'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Check for updates'), findsOneWidget);
        expect(find.text('Include prereleases'), findsOneWidget);

        await tester.tap(find.text('Check for updates'));
        await tester.pumpAndSettle();

        expect(fetchCalled, isTrue);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(SettingsScreen)),
        );
        expect(
          container.read(appUpdateControllerProvider).includePrereleases,
          isTrue,
        );
        expect(
          find.textContaining('You are on the latest version'),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Include prereleases'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Include prereleases'));
        await tester.pumpAndSettle();
        expect(
          container.read(appUpdateControllerProvider).includePrereleases,
          isFalse,
        );
        expect(await AppUpdatePreferences.getIncludePrereleases(), isFalse);
      },
    );
  });
}
