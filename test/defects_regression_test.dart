import 'dart:io';

import 'package:ateno/app.dart';
import 'package:ateno/features/debug/design_gallery_screen.dart';
import 'package:ateno/features/settings/settings_screen.dart';
import 'package:ateno/shared/theme/app_colors.dart';
import 'package:ateno/shared/theme/app_theme.dart';
import 'package:ateno/shared/theme/ateno_tokens.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpPastSplash(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 750));
  for (int i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets(
    'Bottom navigation fits four tabs with no + tab at 1.0x and 1.3x font scale',
    (tester) async {
      // Match emulator logical size (1080x2400 @ 420dpi -> ~411x914 dp)
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(411, 914));

      for (final scale in [1.0, 1.3]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await tester.pumpWidget(const ProviderScope(child: AtenoApp()));
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        });
        await _pumpPastSplash(tester);

        expect(find.byType(FloatingActionButton), findsNothing);
        const labels = ['Home', 'Calendar', 'Subjects', 'Planner'];
        Rect? previous;
        for (final label in labels) {
          final rect = tester.getRect(find.text(label));
          expect(rect.width, greaterThan(0));
          if (previous != null) {
            expect(
              rect.left,
              greaterThanOrEqualTo(previous.right - 0.5),
              reason: '$label tab must not overlap the previous tab at ${scale}x',
            );
          }
          previous = rect;
        }
        expect(
          tester.getRect(find.text('Planner')).right,
          lessThanOrEqualTo(411),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Bottom navigation bar follows system Dark mode and AMOLED overrides',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await tester.pumpWidget(const ProviderScope(child: AtenoApp()));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
      await _pumpPastSplash(tester);

      Color navBgColor() {
        final shellScaffold = tester
            .widgetList<Scaffold>(find.byType(Scaffold))
            .firstWhere((s) => s.bottomNavigationBar != null);
        final bar = shellScaffold.bottomNavigationBar! as Container;
        return (bar.decoration! as BoxDecoration).color!;
      }

      expect(
        navBgColor(),
        AtenoTokens.resolve(mode: AppColorMode.light).surfaceCard,
      );

      // Flip system brightness to Dark without restarting the shell.
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();

      expect(
        navBgColor(),
        AtenoTokens.resolve(mode: AppColorMode.dark).surfaceCard,
      );
    },
  );

  testWidgets(
    'Cobalt accent chip sets white checkmark locally without affecting Motion chips',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.build(mode: AppColorMode.light),
            home: const DesignGalleryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cobaltChip = tester.widget<ChoiceChip>(
        find.ancestor(
          of: find.text('Cobalt (#2563EB)'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(cobaltChip.checkmarkColor, Colors.white);

      final motionChip = tester.widget<ChoiceChip>(
        find.ancestor(
          of: find.text('Motion: Full'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(motionChip.checkmarkColor, isNull);
    },
  );

  testWidgets('SettingsScreen uses capitalized notification subtitles', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(411, 2500));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.build(mode: AppColorMode.light),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    const exactSubtitle =
        'On means it rings at the exact minute but needs a system permission; off means it may arrive a few minutes late.';
    const catchUpSubtitle =
        'Re-checks reminders about every 15 minutes so they survive reboots and background kills';

    expect(find.text(exactSubtitle), findsOneWidget);
    expect(find.text(catchUpSubtitle), findsOneWidget);
  });

  testWidgets('SettingsScreen renders Obsidian-style grouped sections with icons', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(411, 5000));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.build(mode: AppColorMode.dark),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final section in [
      'Semester',
      'Attendance',
      'Lecture Schedule',
      'App',
      'Notifications & Reminders',
      'Data',
    ]) {
      expect(
        find.byKey(ValueKey('settings_section_$section')),
        findsOneWidget,
        reason: '$section should render as a grouped card section',
      );
      expect(find.text(section.toUpperCase()), findsOneWidget);
    }

    // Rows carry leading icons and key labels remain reachable.
    expect(find.byIcon(Icons.event_available_outlined), findsOneWidget);
    expect(find.byIcon(Icons.palette_outlined), findsOneWidget);
    expect(find.byIcon(Icons.system_update_alt_rounded), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
    expect(find.text('Check for updates'), findsOneWidget);
    expect(find.text('Include prereleases'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(
      find.text('Include beta and prerelease builds from GitHub Releases'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  test('Notification small icon drawable exists and backend references it', () {
    final drawable = File(
      'android/app/src/main/res/drawable/ic_stat_ateno.xml',
    );
    expect(drawable.existsSync(), isTrue);
    final xml = drawable.readAsStringSync();
    expect(xml, contains('#FFFFFFFF'));
    expect(xml, contains('viewportWidth="24"'));

    final backendSrc = File(
      'lib/core/services/notification_backend.dart',
    ).readAsStringSync();
    expect(
      backendSrc,
      contains("AndroidInitializationSettings('ic_stat_ateno')"),
    );
    expect(backendSrc, contains("icon: 'ic_stat_ateno'"));
    expect(backendSrc, isNot(contains('@mipmap/launcher_icon')));

    final guardianSrc = File(
      'lib/core/services/reminder_guardian.dart',
    ).readAsStringSync();
    expect(
      guardianSrc,
      contains("AndroidInitializationSettings('ic_stat_ateno')"),
    );
    expect(guardianSrc, contains("icon: 'ic_stat_ateno'"));
  });
}
