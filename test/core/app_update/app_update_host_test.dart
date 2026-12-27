import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ateno/core/app_update/app_update.dart';
import 'package:ateno/core/app_update/app_update_host.dart';
import 'package:ateno/features/settings/settings_screen.dart';
import 'package:ateno/shared/theme/app_colors.dart';
import 'package:ateno/shared/theme/app_theme.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _validSha =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

String _manifestJson({
  int versionCode = 2,
  String versionName = '1.0.5-pr25-pr26.abcdef1',
  bool mandatory = false,
  int? minSupportedVersionCode,
  int sizeBytes = 10485760,
  String? releaseNotes =
      "## What's new\n- Faster startup and update checks\n- Cleaner Plus Menu pills\n\n---\nPhone-test prerelease build **v1.0.5**",
}) => jsonEncode(<String, dynamic>{
  'versionCode': versionCode,
  'versionName': versionName,
  'tagName': 'v$versionName-pr25-pr26.abcdef1',
  'apkUrl': 'https://example.com/ateno-$versionName.apk',
  'sha256': _validSha,
  'sizeBytes': sizeBytes,
  'prerelease': true,
  'mandatory': mandatory,
  'minSupportedVersionCode': ?minSupportedVersionCode,
  'releaseNotes': ?releaseNotes,
});

class _FakePlatform extends AppUpdatePlatform {
  _FakePlatform({
    this.installed = 1,
    this.installedVersionName = '1.0.4',
    this.canInstall = true,
    this.useBackgroundDownload = false,
    this.downloadDir = 'unused',
  });

  int installed;
  String installedVersionName;
  bool canInstall;
  final bool useBackgroundDownload;
  String downloadDir;
  int settingsOpened = 0;
  int startBgCalls = 0;
  int cancelBgCalls = 0;
  int clearBgCalls = 0;
  BackgroundDownloadState? bgState;
  void Function(BackgroundDownloadState state)? _onBgStateChanged;
  final List<File> installedApks = <File>[];

  @override
  bool get supportsBackgroundDownload => useBackgroundDownload;

  @override
  Future<int> installedVersionCode() async => installed;

  @override
  Future<InstalledAppInfo> installedAppInfo() async => InstalledAppInfo(
    packageName: 'com.ateno.app',
    versionName: installedVersionName,
    versionCode: installed,
  );

  @override
  Future<ApkArchiveInfo?> inspectApkArchive(File apk) async => null;

  @override
  Future<String> downloadDirectoryPath() async => downloadDir;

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

  @override
  void setBackgroundListeners({
    void Function(BackgroundDownloadState state)? onStateChanged,
    VoidCallback? onOpenUpdateRequested,
  }) {
    _onBgStateChanged = onStateChanged;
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
    startBgCalls += 1;
    bgState = BackgroundDownloadState(
      status: BackgroundDownloadStatus.downloading,
      url: url.toString(),
      destinationPath: destinationPath,
      expectedSha256: expectedSha256,
      displayVersion: displayVersion,
      tagName: tagName,
      receivedBytes: 0,
      totalBytes: sizeBytes,
    );
    return bgState;
  }

  void emitBgState(BackgroundDownloadState state) {
    bgState = state;
    _onBgStateChanged?.call(state);
  }

  @override
  Future<void> cancelBackgroundDownload() async {
    cancelBgCalls += 1;
    bgState = const BackgroundDownloadState(
      status: BackgroundDownloadStatus.cancelled,
    );
  }

  @override
  Future<BackgroundDownloadState?> getBackgroundDownloadStatus() async =>
      bgState;

  @override
  Future<void> clearBackgroundDownloadStatus() async {
    clearBgCalls += 1;
    bgState = const BackgroundDownloadState(
      status: BackgroundDownloadStatus.idle,
    );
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

Future<ProviderContainer> _pumpHost(
  WidgetTester tester, {
  required AppUpdateConfig config,
  required AppUpdateService service,
  bool waitForStartupAnimation = false,
  bool settle = true,
  AppColorMode mode = AppColorMode.light,
  Widget? child,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: <Override>[
        appUpdateConfigProvider.overrideWithValue(config),
        appUpdateServiceProvider.overrideWithValue(service),
      ],
      child: MaterialApp(
        theme: AppTheme.build(mode: mode),
        home: AppUpdateHost(
          waitForStartupAnimation: waitForStartupAnimation,
          child: child ?? const Scaffold(body: Center(child: Text('Home'))),
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return ProviderScope.containerOf(tester.element(find.byType(AppUpdateHost)));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('AppUpdateHost & AppUpdateDialog', () {
    testWidgets(
      'waits for opening animation then shows Update available, version, What\'s new, size, and Update/Later',
      (WidgetTester tester) async {
        final _TestUpdateService service = _TestUpdateService(
          platform: _FakePlatform(installed: 1, installedVersionName: '1.0.4'),
          fetcher: (Uri uri) async => _manifestJson(),
        );

        final ProviderContainer container = await _pumpHost(
          tester,
          config: _testConfig,
          service: service,
          waitForStartupAnimation: true,
        );

        // Before startup animation completes, popup has not appeared yet.
        expect(find.text('Update available'), findsNothing);

        container
            .read(appUpdateControllerProvider.notifier)
            .markStartupAnimationCompleted();
        await tester.pumpAndSettle();

        expect(find.text('Update available'), findsOneWidget);
        expect(find.text('Ateno 1.0.5'), findsOneWidget);
        expect(find.text('v1.0.4 → v1.0.5'), findsOneWidget);
        expect(find.text('· 10.0 MB'), findsOneWidget);
        expect(find.text("What's new"), findsOneWidget);
        expect(
          find.text(
            '• Faster startup and update checks\n• Cleaner Plus Menu pills',
          ),
          findsOneWidget,
        );
        expect(find.text('Update'), findsOneWidget);
        expect(find.text('Later'), findsOneWidget);
        expect(find.text('Prerelease'), findsNothing);
        expect(find.textContaining('pr25'), findsNothing);
        expect(find.textContaining('Phone-test prerelease'), findsNothing);
      },
    );

    testWidgets(
      'falls back cleanly when release notes are empty and works in Dark/AMOLED',
      (WidgetTester tester) async {
        for (final AppColorMode mode in <AppColorMode>[
          AppColorMode.light,
          AppColorMode.dark,
          AppColorMode.amoled,
        ]) {
          final _TestUpdateService service = _TestUpdateService(
            platform: _FakePlatform(installed: 1),
            fetcher: (Uri uri) async => _manifestJson(releaseNotes: '   '),
          );

          await _pumpHost(
            tester,
            config: _testConfig,
            service: service,
            mode: mode,
          );

          expect(find.text("What's new"), findsOneWidget);
          expect(find.text(defaultUpdateWhatsNewFallback), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'no popup when already up to date on app open, and offline auto-check fails silently',
      (WidgetTester tester) async {
        // 1. Up to date on app open -> silent.
        final _TestUpdateService upToDateService = _TestUpdateService(
          platform: _FakePlatform(installed: 2, installedVersionName: '1.0.5'),
          fetcher: (Uri uri) async => _manifestJson(versionCode: 2),
        );
        final ProviderContainer c1 = await _pumpHost(
          tester,
          config: _testConfig,
          service: upToDateService,
        );
        expect(find.text('Update available'), findsNothing);
        expect(
          c1.read(appUpdateControllerProvider).status,
          AppUpdateCheckStatus.upToDate,
        );

        // 2. Offline failure on app open -> silent, no error surfaced.
        final _TestUpdateService offlineService = _TestUpdateService(
          platform: _FakePlatform(installed: 1),
          fetcher: (Uri uri) async =>
              throw const AppUpdateException('No internet connection.'),
        );
        final ProviderContainer c2 = await _pumpHost(
          tester,
          config: _testConfig,
          service: offlineService,
          child: const SettingsScreen(),
        );
        expect(find.text('Update available'), findsNothing);
        expect(find.textContaining('No internet connection.'), findsNothing);
        expect(
          c2.read(appUpdateControllerProvider).status,
          AppUpdateCheckStatus.idle,
        );
      },
    );

    testWidgets(
      'Later, back press, and outside tap suppress for current session only, show on new app open and manual check',
      (WidgetTester tester) async {
        final _TestUpdateService service = _TestUpdateService(
          platform: _FakePlatform(installed: 1),
          fetcher: (Uri uri) async => _manifestJson(),
        );

        await tester.binding.setSurfaceSize(const Size(411, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ProviderContainer container = await _pumpHost(
          tester,
          config: _testConfig,
          service: service,
          settle: false,
          child: const SettingsScreen(),
        );
        expect(find.text('Update available'), findsOneWidget);

        // Tap Later -> suppressed for current session.
        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
        expect(find.text('Update available'), findsNothing);

        // Repeated automatic check within same session does not re-show.
        await container
            .read(appUpdateControllerProvider.notifier)
            .checkForUpdates(manual: false);
        await tester.pumpAndSettle();
        expect(find.text('Update available'), findsNothing);

        // Manual Check for updates ALWAYS shows it.
        await tester.scrollUntilVisible(
          find.text('Check for updates'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Check for updates'));
        await tester.pumpAndSettle();
        expect(find.text('Update available'), findsOneWidget);

        // Back press behaves like Later.
        final bool handled = await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(handled, isTrue);
        expect(find.text('Update available'), findsNothing);

        // New cold app open (fresh ProviderScope even with recent lastCheckTime) shows popup again.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await _pumpHost(tester, config: _testConfig, service: service);
        expect(find.text('Update available'), findsOneWidget);

        // Tapping outside scrim behaves like Later.
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(find.text('Update available'), findsNothing);
      },
    );

    testWidgets(
      'racing app-open and manual checks do not stack duplicate popups',
      (WidgetTester tester) async {
        final Completer<String> gate = Completer<String>();
        var fetchCount = 0;
        final _TestUpdateService service = _TestUpdateService(
          platform: _FakePlatform(installed: 1),
          fetcher: (Uri uri) {
            fetchCount += 1;
            return gate.future;
          },
        );

        await tester.binding.setSurfaceSize(const Size(411, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final ProviderContainer container = await _pumpHost(
          tester,
          config: _testConfig,
          service: service,
          settle: false,
          child: const SettingsScreen(),
        );

        // Auto-check is still in-flight; manual check triggers while checking.
        unawaited(
          container
              .read(appUpdateControllerProvider.notifier)
              .checkForUpdates(manual: true),
        );
        gate.complete(_manifestJson());
        await tester.pumpAndSettle();

        expect(fetchCount, 1);
        expect(find.byType(AppUpdateDialog), findsOneWidget);
      },
    );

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

    testWidgets(
      'Update dismisses popup, continues download, Settings shows progress & reattaches for cancel/retry',
      (WidgetTester tester) async {
        final Completer<File> gate = Completer<File>();
        final _FakePlatform platform = _FakePlatform(installed: 1);
        final _TestUpdateService service = _TestUpdateService(
          platform: platform,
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

        await tester.binding.setSurfaceSize(const Size(411, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await _pumpHost(
          tester,
          config: _testConfig,
          service: service,
          child: const SettingsScreen(),
        );

        await tester.tap(find.text('Update'));
        await tester.pump();

        // Update dismisses popup right as download starts.
        expect(find.text('Update available'), findsNothing);

        // Settings reflects active progress and tapping Check for updates reattaches cleanly.
        await tester.scrollUntilVisible(
          find.text('Check for updates'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Downloading update… 50%'), findsOneWidget);

        await tester.tap(find.text('Check for updates'));
        await tester.pump();
        expect(find.text('Update available'), findsOneWidget);
        expect(find.textContaining('Downloading… 50%'), findsOneWidget);
        expect(find.text('Hide'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Update'), findsOneWidget);
      },
    );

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
        await tester.tap(find.text('Update'));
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
      await tester.tap(find.text('Update'));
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
      'Settings manual Check for updates shows up-to-date, retryable error, and toggles prereleases',
      (WidgetTester tester) async {
        bool shouldFail = false;
        final _FakePlatform platform = _FakePlatform(
          installed: 2,
          installedVersionName: '1.0.5',
        );

        await tester.binding.setSurfaceSize(const Size(411, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await _pumpHost(
          tester,
          config: _testConfig,
          service: _TestUpdateService(
            platform: platform,
            fetcher: (Uri uri) async {
              if (shouldFail) {
                throw const AppUpdateException('Offline error.');
              }
              return _manifestJson(versionCode: 2);
            },
          ),
          child: const SettingsScreen(),
        );

        await tester.scrollUntilVisible(
          find.text('Check for updates'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Check for updates'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('You are on the latest version'),
          findsOneWidget,
        );

        // Manual check failure surfaces retryable error snackbar.
        shouldFail = true;
        await tester.tap(find.text('Check for updates'));
        await tester.pumpAndSettle();
        expect(find.text('Offline error.'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        shouldFail = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('You are on the latest version'),
          findsOneWidget,
        );

        // Include prereleases toggle still works cleanly.
        await tester.scrollUntilVisible(
          find.text('Include prereleases'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Include prereleases'));
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(SettingsScreen)),
        );
        expect(
          container.read(appUpdateControllerProvider).includePrereleases,
          isFalse,
        );
        expect(await AppUpdatePreferences.getIncludePrereleases(), isFalse);
      },
    );

    testWidgets(
      'background service download starts when Update tapped, survives paused/resumed, and installs on return',
      (WidgetTester tester) async {
        final Directory tempDir = Directory.systemTemp.createTempSync(
          'ateno_bg_test_',
        );
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });
        final File stagedApk = File('${tempDir.path}/ateno-1.0.5.apk')
          ..writeAsBytesSync(<int>[1, 2, 3, 4]);

        final _FakePlatform platform = _FakePlatform(
          installed: 1,
          useBackgroundDownload: true,
          downloadDir: tempDir.path,
        );
        final _TestUpdateService service = _TestUpdateService(
          platform: platform,
          fetcher: (Uri uri) async => _manifestJson(),
        );

        await _pumpHost(tester, config: _testConfig, service: service);
        await tester.tap(find.text('Update'));
        await tester.pump();
        await tester.pump();

        expect(platform.startBgCalls, 1);
        expect(platform.cancelBgCalls, 0);
        // Popup dismisses right when background download starts.
        expect(find.text('Update available'), findsNothing);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();

        platform.bgState = BackgroundDownloadState(
          status: BackgroundDownloadStatus.completed,
          url: 'https://example.com/ateno-1.0.5.apk',
          destinationPath: stagedApk.path,
          expectedSha256: _validSha,
          displayVersion: 'v1.0.5',
          tagName: 'v1.0.5-pr25-pr26.abcdef1',
          receivedBytes: 10485760,
          totalBytes: 10485760,
        );

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        await tester.pumpAndSettle();

        expect(platform.cancelBgCalls, 0);
        expect(platform.installedApks, hasLength(1));
        expect(platform.installedApks.single.path, stagedApk.path);
        expect(find.text('Update failed. Please try again.'), findsNothing);
        expect(
          find.textContaining('Confirm the Android installer prompt'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Toggling Include prereleases clears stale pending prerelease update',
      (WidgetTester tester) async {
        final _FakePlatform platform = _FakePlatform(
          installed: 7,
          installedVersionName: '1.0.6-beta.1',
        );
        await _pumpHost(
          tester,
          config: _testConfig,
          service: _TestUpdateService(
            platform: platform,
            fetcher: (Uri uri) async => _manifestJson(
              versionCode: 8,
              versionName: '1.0.7-beta.1',
            ),
          ),
          waitForStartupAnimation: true,
          child: const SettingsScreen(),
        );

        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(AppUpdateHost)),
        );
        final AppUpdateController controller = container.read(
          appUpdateControllerProvider.notifier,
        );
        final AppUpdateCheckResult? result = await controller.checkForUpdates(
          manual: true,
        );
        await tester.pumpAndSettle();
        expect(result?.decision, isNot(AppUpdateDecision.none));
        expect(find.byType(AppUpdateDialog), findsOneWidget);

        await controller.setIncludePrereleases(false);
        await tester.pumpAndSettle();
        final AppUpdateControllerState state = container.read(
          appUpdateControllerProvider,
        );
        expect(state.includePrereleases, isFalse);
        expect(state.pendingResult, isNull);
        expect(state.latestCheckedManifest, isNull);
        expect(state.status, AppUpdateCheckStatus.idle);
        expect(state.dialogVisible, isFalse);
        expect(find.byType(AppUpdateDialog), findsNothing);
      },
    );

    testWidgets(
      'Completed background download is cleared on relaunch when already installed',
      (WidgetTester tester) async {
        final Directory tempDir = Directory.systemTemp.createTempSync(
          'ateno_bg_relaunch_',
        );
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });
        final File stagedApk = File('${tempDir.path}/ateno-1.0.7.apk')
          ..writeAsBytesSync(<int>[1, 2, 3, 4]);
        final _FakePlatform platform = _FakePlatform(
          installed: 8,
          installedVersionName: '1.0.7-beta.1',
          useBackgroundDownload: true,
          downloadDir: tempDir.path,
        )..bgState = BackgroundDownloadState(
            status: BackgroundDownloadStatus.completed,
            url: 'https://example.com/ateno-1.0.7.apk',
            destinationPath: stagedApk.path,
            expectedSha256: _validSha,
            displayVersion: 'v1.0.7-beta.1.abcdef1',
            tagName: 'v1.0.7-beta.1.abcdef1',
            receivedBytes: 165000000,
            totalBytes: 165000000,
          );

        final ProviderContainer container = await _pumpHost(
          tester,
          config: _testConfig,
          service: _TestUpdateService(
            platform: platform,
            fetcher: (Uri uri) async => _manifestJson(
              versionCode: 8,
              versionName: '1.0.7-beta.1',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(platform.installedApks, isEmpty);
        expect(platform.clearBgCalls, greaterThanOrEqualTo(1));
        final AppUpdateControllerState state = container.read(
          appUpdateControllerProvider,
        );
        expect(state.pendingResult, isNull);
        expect(state.status, AppUpdateCheckStatus.upToDate);
        expect(find.byType(AppUpdateDialog), findsNothing);
      },
    );
  });
}
