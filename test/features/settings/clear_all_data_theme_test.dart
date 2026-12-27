import 'package:ateno/app.dart';
import 'package:ateno/core/database/app_database.dart';
import 'package:ateno/core/providers/database_provider.dart';
import 'package:ateno/core/providers/theme_provider.dart';
import 'package:ateno/core/utils/constants.dart';
import 'package:ateno/features/settings/settings_screen.dart';
import 'package:ateno/shared/theme/app_colors.dart';
import 'package:ateno/shared/theme/ateno_tokens.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets(
    'Clear All Data resets theme to defaults even when a preloaded theme exists',
    (tester) async {
      // Simulate a cold start that preloaded a non-default (Dark) theme.
      SharedPreferences.setMockInitialValues(<String, Object>{
        prefThemeMode: AppThemePreference.dark.name,
      });
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(411, 914));

      late ProviderContainer container;
      final AppDatabase db = AppDatabase(NativeDatabase.memory());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            preloadedThemeSettingsProvider.overrideWithValue(
              const ThemeSettings(themeMode: AppThemePreference.dark),
            ),
            databaseProvider.overrideWithValue(db),
          ],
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
        // Flush zero-duration timers drift schedules while providers dispose.
        for (int i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 1));
        }
      });

      // Past splash -> Home.
      await tester.pump();
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
        container.read(themeSettingsProvider).themeMode,
        AppThemePreference.dark,
      );

      // Home -> Settings.
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      // Scroll to and tap "Clear All Data", then confirm the dialog.
      await tester.scrollUntilVisible(
        find.text('Clear All Data'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      await tester.tap(find.text('Clear All Data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Everything'));
      // _clearAllData awaits real async work (drift clear + SharedPreferences);
      // pumpAndSettle can hang on Home's ambient animations, so pump bounded.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // Theme state and persisted preference must return to defaults, not the
      // stale preloaded Dark theme.
      final ThemeSettings resetSettings = container.read(themeSettingsProvider);
      expect(resetSettings.themeMode, AppThemePreference.system);
      expect(resetSettings.accentPalette, AtenoAccentPalette.cobalt);
      expect(resetSettings.cornerStyle, AtenoCornerStyle.standard);
      expect(resetSettings.cardStyle, AtenoCardStyle.tonal);
      expect(resetSettings.density, AtenoDensity.comfortable);
      expect(resetSettings.useDynamicColor, isFalse);
      expect(container.read(themeModeProvider), AppThemePreference.system);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(prefThemeMode), isNull);
      expect(prefs.getString(prefAccentPalette), isNull);
      expect(prefs.getString(prefMotionMode), isNull);

      // App is back on Home with default (light/system) tokens.
      final homeContext = tester.element(find.byIcon(Icons.settings_outlined));
      expect(
        AtenoTokens.of(homeContext).mode,
        AppColorMode.light,
      );
    },
  );
}
