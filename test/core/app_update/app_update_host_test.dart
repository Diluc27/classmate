import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ateno/app.dart';
import 'package:ateno/core/app_update/app_update.dart';
import 'package:ateno/core/app_update/app_update_host.dart';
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
  String? releaseNotes = 'Bug fixes and speed-ups.',
}) => jsonEncode(<String, dynamic>{
  'versionCode': versionCode,
  'versionName': versionName,
  'apkUrl': 'https://example.com/ateno-$versionName.apk',
  'sha256': _validSha,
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

Future<Stream<List<int>>> _unusedByteFetcher(
  Uri uri,
  void Function(int? totalBytes) onTotalBytes,
) async => const Stream<List<int>>.empty();

class _TestUpdateService extends AppUpdateService {
  // The base constructor also needs byteFetcher and platform, so the fetcher
  // cannot be forwarded as a lone super parameter.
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

  Future<File> Function(AppUpdateProgress? onProgress)? onDownload;

  @override
  Future<File> downloadAndVerify({
    required AppUpdateManifest manifest,
    AppUpdateProgress? onProgress,
  }) {
    final Future<File> Function(AppUpdateProgress? onProgress)? handler =
        onDownload;
    if (handler == null) {
      onProgress?.call(1, 1);
      return Future<File>.value(File('ateno-${manifest.versionCode}.apk'));
    }
    return handler(onProgress);
  }
}

Future<File> _instantDownload(AppUpdateProgress? onProgress) async {
  onProgress?.call(1, 1);
  return File('ateno-2.apk');
}

Future<void> _pumpHost(
  WidgetTester tester, {
  required AppUpdateConfig config,
  required AppUpdateService service,
  Widget? child,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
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

final AppUpdateConfig _enabledConfig = AppUpdateConfig(
  manifestUrl: Uri.parse('https://example.com/manifest.json'),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('AppUpdateHost', () {
    testWidgets('does nothing when no manifest URL is configured', (
      WidgetTester tester,
    ) async {
      var fetchCalls = 0;
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(),
        fetcher: (Uri uri) async {
          fetchCalls += 1;
          return _manifestJson();
        },
      );

      await _pumpHost(
        tester,
        config: const AppUpdateConfig(),
        service: service,
      );

      expect(fetchCalls, 0);
      expect(find.text('Update available'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('optional update shows version and notes and can be deferred', (
      WidgetTester tester,
    ) async {
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async => _manifestJson(
          versionName: '1.0.1',
          releaseNotes: 'Bug fixes and speed-ups.',
        ),
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Version 1.0.1 (build 2)'), findsOneWidget);
      expect(find.text('Bug fixes and speed-ups.'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(find.text('Update now'), findsOneWidget);

      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('optional update can be dismissed by tapping the barrier', (
      WidgetTester tester,
    ) async {
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async => _manifestJson(releaseNotes: null),
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);
      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Release notes'), findsNothing);

      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('mandatory update cannot be dismissed', (
      WidgetTester tester,
    ) async {
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async => _manifestJson(mandatory: true),
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);

      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Later'), findsNothing);
      expect(find.text('Update now'), findsOneWidget);

      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();

      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Update now'), findsOneWidget);
    });

    testWidgets('mandatory update applies below minSupportedVersionCode', (
      WidgetTester tester,
    ) async {
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async =>
            _manifestJson(mandatory: false, minSupportedVersionCode: 2),
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);

      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Later'), findsNothing);
    });

    testWidgets('optional update shows progress and installs', (
      WidgetTester tester,
    ) async {
      final _FakePlatform platform = _FakePlatform(installed: 1);
      final Completer<void> gate = Completer<void>();
      final _TestUpdateService service = _TestUpdateService(
        platform: platform,
        fetcher: (Uri uri) async => _manifestJson(),
        onDownload: (AppUpdateProgress? onProgress) async {
          onProgress?.call(512, 1024);
          await gate.future;
          onProgress?.call(1024, 1024);
          return File('ateno-2.apk');
        },
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);
      await tester.tap(find.text('Update now'));
      await tester.pump();

      expect(find.text('Downloading update… 50%'), findsOneWidget);
      final LinearProgressIndicator bar = tester.widget(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, 0.5);

      gate.complete();
      await tester.pumpAndSettle();

      expect(platform.installedApks, hasLength(1));
      expect(platform.installedApks.single.path, 'ateno-2.apk');
      expect(find.text('Update available'), findsNothing);
    });

    testWidgets('mandatory update keeps the dialog for reinstalling', (
      WidgetTester tester,
    ) async {
      final _FakePlatform platform = _FakePlatform(installed: 1);
      final _TestUpdateService service = _TestUpdateService(
        platform: platform,
        fetcher: (Uri uri) async => _manifestJson(mandatory: true),
        onDownload: _instantDownload,
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);
      await tester.tap(find.text('Update now'));
      await tester.pumpAndSettle();

      expect(platform.installedApks, hasLength(1));
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Install update'), findsOneWidget);
      expect(find.text('Later'), findsNothing);

      await tester.tap(find.text('Install update'));
      await tester.pumpAndSettle();

      expect(platform.installedApks, hasLength(2));
      expect(find.text('Update required'), findsOneWidget);
    });

    testWidgets('permission-required path opens settings and retries', (
      WidgetTester tester,
    ) async {
      final _FakePlatform platform = _FakePlatform(
        installed: 1,
        canInstall: false,
      );
      final _TestUpdateService service = _TestUpdateService(
        platform: platform,
        fetcher: (Uri uri) async => _manifestJson(),
        onDownload: _instantDownload,
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);
      await tester.tap(find.text('Update now'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('permission to install unknown apps'),
        findsOneWidget,
      );
      expect(find.text('Open settings'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(platform.installedApks, isEmpty);

      await tester.tap(find.text('Open settings'));
      await tester.pump();
      expect(platform.settingsOpened, 1);

      platform.canInstall = true;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(platform.installedApks, hasLength(1));
      expect(find.text('Update available'), findsNothing);
    });

    testWidgets('download error shows a clear state and Retry recovers', (
      WidgetTester tester,
    ) async {
      final _FakePlatform platform = _FakePlatform(installed: 1);
      var attempts = 0;
      final _TestUpdateService service = _TestUpdateService(
        platform: platform,
        fetcher: (Uri uri) async => _manifestJson(),
        onDownload: (AppUpdateProgress? onProgress) async {
          attempts += 1;
          if (attempts == 1) {
            throw const AppUpdateException(
              'Downloaded APK failed SHA-256 verification.',
            );
          }
          return _instantDownload(onProgress);
        },
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);
      await tester.tap(find.text('Update now'));
      await tester.pumpAndSettle();

      expect(
        find.text('Downloaded APK failed SHA-256 verification.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(platform.installedApks, isEmpty);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(platform.installedApks, hasLength(1));
      expect(find.text('Update available'), findsNothing);
    });

    testWidgets('Later suppresses that version across app opens until newer', (
      WidgetTester tester,
    ) async {
      int servedVersion = 2;
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async => _manifestJson(
          versionCode: servedVersion,
          versionName: '1.0.$servedVersion',
        ),
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);
      expect(find.text('Version 1.0.2 (build 2)'), findsOneWidget);

      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsNothing);

      // Re-opening via app lifecycle resume does not prompt again for v2.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsNothing);

      // Cold restart with the same versionCode stays suppressed.
      await _pumpHost(tester, config: _enabledConfig, service: service);
      expect(find.text('Update available'), findsNothing);

      // A newer versionCode prompts again on next app open.
      servedVersion = 3;
      await _pumpHost(tester, config: _enabledConfig, service: service);
      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Version 1.0.3 (build 3)'), findsOneWidget);
    });

    testWidgets('barrier dismiss shows again on next app open and resume', (
      WidgetTester tester,
    ) async {
      var checks = 0;
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async {
          checks += 1;
          return _manifestJson(versionCode: 2, versionName: '1.0.1');
        },
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);
      expect(checks, 1);
      expect(find.text('Update available'), findsOneWidget);

      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsNothing);

      // Resume from background counts as another app open when Later wasn't tapped.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(checks, 2);
      expect(find.text('Update available'), findsOneWidget);

      // Cold restart also shows again because Later was not chosen.
      await _pumpHost(tester, config: _enabledConfig, service: service);
      expect(checks, 3);
      expect(find.text('Update available'), findsOneWidget);
    });

    testWidgets('mandatory update overrides previous Later for same version', (
      WidgetTester tester,
    ) async {
      bool mandatory = false;
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async =>
            _manifestJson(versionCode: 2, mandatory: mandatory),
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.text('Update available'), findsNothing);

      mandatory = true;
      await _pumpHost(tester, config: _enabledConfig, service: service);
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Later'), findsNothing);
    });

    testWidgets('resume while dialog is open does not interrupt active flow', (
      WidgetTester tester,
    ) async {
      var checks = 0;
      final _FakePlatform platform = _FakePlatform(
        installed: 1,
        canInstall: false,
      );
      final _TestUpdateService service = _TestUpdateService(
        platform: platform,
        fetcher: (Uri uri) async {
          checks += 1;
          return _manifestJson();
        },
        onDownload: _instantDownload,
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);
      await tester.tap(find.text('Update now'));
      await tester.pumpAndSettle();
      expect(find.text('Open settings'), findsOneWidget);

      // User returns from Android unknown-sources settings.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(checks, 1);
      expect(find.text('Open settings'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('startup check failure is silent', (WidgetTester tester) async {
      final _TestUpdateService service = _TestUpdateService(
        platform: _FakePlatform(installed: 1),
        fetcher: (Uri uri) async => throw const AppUpdateException('offline'),
      );

      await _pumpHost(tester, config: _enabledConfig, service: service);

      expect(find.text('Update available'), findsNothing);
      expect(find.text('Update required'), findsNothing);
      expect(find.text('Home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('AtenoApp hosts the update dialog over navigation', (
    WidgetTester tester,
  ) async {
    final _TestUpdateService service = _TestUpdateService(
      platform: _FakePlatform(installed: 1),
      fetcher: (Uri uri) async =>
          _manifestJson(releaseNotes: 'Integration test notes.'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appUpdateConfigProvider.overrideWithValue(_enabledConfig),
          appUpdateServiceProvider.overrideWithValue(service),
        ],
        child: const AtenoApp(),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    for (int i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('Update available'), findsOneWidget);
    expect(find.text('Integration test notes.'), findsOneWidget);

    await tester.tap(find.text('Later'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Update available'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
