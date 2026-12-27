import 'package:ateno/app.dart';
import 'package:ateno/core/providers/theme_provider.dart';
import 'package:ateno/core/utils/constants.dart';
import 'package:ateno/features/debug/design_gallery_screen.dart';
import 'package:ateno/features/splash/splash_screen.dart';
import 'package:ateno/shared/theme/app_colors.dart';
import 'package:ateno/shared/theme/ateno_tokens.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'Opening animation renders on Light surface and hands off to /home',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        prefThemeMode: AppThemePreference.light.name,
        prefAccentPalette: AtenoAccentPalette.cobalt.name,
        prefMotionMode: MotionPreference.full.name,
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            preloadedThemeSettingsProvider.overrideWithValue(
              const ThemeSettings(
                themeMode: AppThemePreference.light,
                accentPalette: AtenoAccentPalette.cobalt,
                motion: MotionPreference.full,
              ),
            ),
          ],
          child: const AtenoApp(),
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });

      await tester.pump();
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.text('Ateno'), findsOneWidget);
      expect(find.text('YOUR STUDENT PLANNER'), findsOneWidget);

      final Scaffold splashScaffold = tester.widget<Scaffold>(
        find.descendant(
          of: find.byType(SplashScreen),
          matching: find.byType(Scaffold),
        ),
      );
      expect(splashScaffold.backgroundColor, const Color(0xFFF8FAFC));

      // Mid-animation: still showing splash at 600ms
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(SplashScreen), findsOneWidget);

      // Past 1250ms sequence + 250ms fade crossfade -> HomeScreen visible & usable
      await tester.pump(const Duration(milliseconds: 700));
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text("TODAY'S CLASSES"), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
    },
  );

  testWidgets(
    'Opening animation uses Dark and AMOLED token surfaces on frame 1',
    (tester) async {
      for (final entry in <(AppThemePreference, Color)>[
        (AppThemePreference.dark, const Color(0xFF0F172A)),
        (AppThemePreference.amoled, const Color(0xFF000000)),
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              preloadedThemeSettingsProvider.overrideWithValue(
                ThemeSettings(
                  themeMode: entry.$1,
                  accentPalette: AtenoAccentPalette.emerald,
                  motion: MotionPreference.full,
                ),
              ),
            ],
            child: const AtenoApp(),
          ),
        );
        await tester.pump();

        final Scaffold splashScaffold = tester.widget<Scaffold>(
          find.descendant(
            of: find.byType(SplashScreen),
            matching: find.byType(Scaffold),
          ),
        );
        expect(splashScaffold.backgroundColor, entry.$2);

        final CustomPaint arcPaint = tester.widget<CustomPaint>(
          find
              .descendant(
                of: find.byType(SplashScreen),
                matching: find.byWidgetPredicate(
                  (w) => w is CustomPaint && w.painter is AtenoOpeningPainter,
                ),
              )
              .first,
        );
        final AtenoOpeningPainter painter =
            arcPaint.painter! as AtenoOpeningPainter;
        expect(painter.primary, AtenoAccentPalette.emerald.primary);
        expect(painter.showMotionFlourish, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    },
  );

  testWidgets(
    'Reduced motion skips flourish and hands off quickly without blocking',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            preloadedThemeSettingsProvider.overrideWithValue(
              const ThemeSettings(
                themeMode: AppThemePreference.dark,
                motion: MotionPreference.full,
              ),
            ),
          ],
          child: const AtenoApp(),
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });

      await tester.pump();
      final CustomPaint arcPaint = tester.widget<CustomPaint>(
        find
            .descendant(
              of: find.byType(SplashScreen),
              matching: find.byWidgetPredicate(
                (w) => w is CustomPaint && w.painter is AtenoOpeningPainter,
              ),
            )
            .first,
      );
      expect(
        (arcPaint.painter! as AtenoOpeningPainter).showMotionFlourish,
        isFalse,
      );

      // Reduced motion shows the static lockup for ~600ms, well under full.
      await tester.pump(const Duration(milliseconds: 300));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text("TODAY'S CLASSES"), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
    },
  );

  testWidgets(
    'MotionPreference.off shows a brief static lockup then hands off, and warm resume does not re-trigger splash',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            preloadedThemeSettingsProvider.overrideWithValue(
              const ThemeSettings(motion: MotionPreference.off),
            ),
          ],
          child: const AtenoApp(),
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });

      await tester.pump();
      // Static branded lockup stays visible for the minimum off duration.
      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.text('Ateno'), findsOneWidget);
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(SplashScreen), findsNothing);
      expect(find.text("TODAY'S CLASSES"), findsOneWidget);

      // Warm pause + resume stays on /home.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text("TODAY'S CLASSES"), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
    },
  );

  testWidgets(
    'Design Gallery Replay button previews Opening Animation cleanly',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            preloadedThemeSettingsProvider.overrideWithValue(
              const ThemeSettings(
                themeMode: AppThemePreference.dark,
                accentPalette: AtenoAccentPalette.violet,
                motion: MotionPreference.full,
              ),
            ),
          ],
          child: MaterialApp(
            theme:
                AtenoTokens.resolve(mode: AppColorMode.dark).toString().isEmpty
                ? ThemeData.dark()
                : ThemeData.dark().copyWith(
                    extensions: [
                      AtenoTokens.resolve(
                        mode: AppColorMode.dark,
                        settings: const ThemeSettings(
                          themeMode: AppThemePreference.dark,
                          accentPalette: AtenoAccentPalette.violet,
                          motion: MotionPreference.full,
                        ),
                      ),
                    ],
                  ),
            home: const DesignGalleryScreen(),
          ),
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });

      await tester.pump();
      final Finder replayButton = find.widgetWithText(FilledButton, 'Replay');
      await tester.ensureVisible(replayButton);
      await tester.tap(replayButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byType(SplashScreen), findsOneWidget);
      expect(find.byTooltip('Close preview'), findsOneWidget);

      await tester.tap(find.byTooltip('Close preview'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(SplashScreen), findsNothing);
      expect(find.byType(DesignGalleryScreen), findsOneWidget);
    },
  );
}
