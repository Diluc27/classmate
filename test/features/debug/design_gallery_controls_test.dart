import 'package:ateno/app.dart';
import 'package:ateno/core/providers/theme_provider.dart';
import 'package:ateno/core/utils/constants.dart';
import 'package:ateno/features/debug/design_gallery_screen.dart';
import 'package:ateno/features/settings/settings_screen.dart';
import 'package:ateno/shared/theme/app_colors.dart';
import 'package:ateno/shared/theme/ateno_tokens.dart';
import 'package:ateno/shared/widgets/animated_count.dart';
import 'package:ateno/shared/widgets/progress_ring.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpPastSplash(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 750));
  for (int i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pumpNavigation(WidgetTester tester) async {
  for (int i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets(
    'DesignGalleryScreen controls update live app theme, all tabs/settings, and persist across restart',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(411, 914));

      await tester.pumpWidget(const ProviderScope(child: AtenoApp()));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
      await _pumpPastSplash(tester);

      // Navigate from Home -> Settings -> Design Gallery (Debug).
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      await _scrollAndTap(tester, find.text('Design Gallery (Debug)'));
      expect(find.byType(DesignGalleryScreen), findsOneWidget);

      // 1. Change Theme Mode to AMOLED.
      await tester.tap(find.text('AMOLED'));
      await tester.pumpAndSettle();

      // 2. Change Accent Palette to Emerald.
      await _scrollAndTap(tester, find.text('Emerald (#059669)'));

      // 3. Change Motion to Reduced.
      await _scrollAndTap(tester, find.text('Motion: Reduced'));

      // 4. Change Radius to Soft.
      await _scrollAndTap(tester, find.text('Radius: Soft'));

      // 5. Change Card Style to Glass and Density to Compact.
      await _scrollAndTap(tester, find.text('Card: Glass'));
      await _scrollAndTap(tester, find.text('Density: Compact'));

      // Verify Gallery Scaffold & AtenoTokens updated immediately.
      final galleryElement = tester.element(find.byType(DesignGalleryScreen));
      final galleryTheme = Theme.of(galleryElement);
      final galleryTokens = AtenoTokens.of(galleryElement);
      expect(galleryTheme.scaffoldBackgroundColor, Colors.black);
      expect(galleryTokens.mode, AppColorMode.amoled);
      expect(galleryTokens.primary, AtenoAccentPalette.emerald.primary);
      expect(galleryTokens.motion.preference, MotionPreference.reduced);
      expect(
        galleryTokens.radius.lg,
        AtenoRadius.forStyle(AtenoCornerStyle.soft).lg,
      );
      expect(galleryTokens.defaultCardStyle, AtenoCardStyle.glass);
      expect(
        galleryTokens.spacing.md,
        AtenoSpacing.forDensity(AtenoDensity.compact).md,
      );

      // Verify Animate Values updates ProgressRing + AnimatedCount and replays StaggeredList.
      final ringBefore = tester.widget<ProgressRing>(
        find.byType(ProgressRing).first,
      );
      final countBefore = tester.widget<AnimatedCount>(
        find.byType(AnimatedCount).last,
      );
      await tester.tap(find.byTooltip('Animate Values'));
      await tester.pumpAndSettle();
      final ringAfter = tester.widget<ProgressRing>(
        find.byType(ProgressRing).first,
      );
      final countAfter = tester.widget<AnimatedCount>(
        find.byType(AnimatedCount).last,
      );
      expect(ringAfter.progress, isNot(equals(ringBefore.progress)));
      expect(countAfter.value, isNot(equals(countBefore.value)));

      // Pop back to Settings and confirm Settings reflects AMOLED + Reduced immediately.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('AMOLED black'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('AMOLED black'), findsOneWidget);
      expect(find.text('Reduced'), findsOneWidget);

      // Pop back to RootShell (Home) and confirm FAB + BottomNav + Home updated.
      await tester.pageBack();
      await tester.pumpAndSettle();
      final fab = tester.widget<FloatingActionButton>(
        find.byType(FloatingActionButton),
      );
      expect(
        Theme.of(
          tester.element(find.byType(FloatingActionButton)),
        ).floatingActionButtonTheme.backgroundColor,
        AtenoAccentPalette.emerald.primary,
      );
      expect(fab.onPressed, isNotNull);

      final shellScaffold = tester
          .widgetList<Scaffold>(find.byType(Scaffold))
          .firstWhere((s) => s.bottomNavigationBar != null);
      final navContainer = shellScaffold.bottomNavigationBar! as Container;
      expect(
        (navContainer.decoration! as BoxDecoration).color,
        AtenoTokens.resolve(mode: AppColorMode.amoled).surfaceCard,
      );
      expect(AppColors.primary, AtenoAccentPalette.emerald.primary);

      // Visit Calendar, Subjects, Planner tabs cleanly with updated theme.
      for (final tab in ['Calendar', 'Subjects', 'Planner']) {
        await tester.tap(find.text(tab));
        await _pumpNavigation(tester);
        expect(tester.takeException(), isNull);
      }

      // Verify SharedPreferences actually stored every selection.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(prefThemeMode), 'amoled');
      expect(prefs.getString(prefAccentPalette), 'emerald');
      expect(prefs.getString(prefMotionMode), 'reduced');
      expect(prefs.getString(prefCornerStyle), 'soft');
      expect(prefs.getString(prefCardStyle), 'glass');
      expect(prefs.getString(prefDensity), 'compact');

      // Simulate full app restart with a fresh ProviderScope retaining SharedPreferences.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(const ProviderScope(child: AtenoApp()));
      await _pumpPastSplash(tester);

      final restartedContext = tester.element(
        find.byType(FloatingActionButton),
      );
      final restoredTokens = AtenoTokens.of(restartedContext);
      expect(restoredTokens.mode, AppColorMode.amoled);
      expect(restoredTokens.primary, AtenoAccentPalette.emerald.primary);
      expect(restoredTokens.motion.preference, MotionPreference.reduced);
      expect(
        restoredTokens.radius.lg,
        AtenoRadius.forStyle(AtenoCornerStyle.soft).lg,
      );
      expect(restoredTokens.defaultCardStyle, AtenoCardStyle.glass);
      expect(
        restoredTokens.spacing.md,
        AtenoSpacing.forDensity(AtenoDensity.compact).md,
      );
      expect(AppColors.primary, AtenoAccentPalette.emerald.primary);

      // Switch back to Home tab so Home renders cleanly after restart (and resets global _router to /home).
      await tester.tap(find.text('Home'));
      await _pumpNavigation(tester);
      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DesignGalleryScreen supports all 8 accents, Light/Dark/System themes, and Reset',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(411, 914));

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const AtenoApp();
            },
          ),
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
      await _pumpPastSplash(tester);

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      await _scrollAndTap(tester, find.text('Design Gallery (Debug)'));

      // Exercise all 8 accent palettes.
      for (final palette in AtenoAccentPalette.values) {
        final chipFinder = find.text('${palette.label} (${palette.hex})');
        await tester.tap(chipFinder);
        await tester.pumpAndSettle();
        expect(container.read(themeSettingsProvider).accentPalette, palette);
        expect(
          AtenoTokens.of(
            tester.element(find.byType(DesignGalleryScreen)),
          ).primary,
          palette.primary,
        );
      }

      // Exercise Light, Dark, and System theme modes.
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(
        AtenoTokens.of(tester.element(find.byType(DesignGalleryScreen))).mode,
        AppColorMode.dark,
      );

      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(
        AtenoTokens.of(tester.element(find.byType(DesignGalleryScreen))).mode,
        AppColorMode.light,
      );

      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(
        AtenoTokens.of(tester.element(find.byType(DesignGalleryScreen))).mode,
        AppColorMode.dark,
      );

      // Reset restores defaults and updates UI + provider.
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(container.read(themeSettingsProvider), const ThemeSettings());
      expect(tester.takeException(), isNull);
    },
  );
}
