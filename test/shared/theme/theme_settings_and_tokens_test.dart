// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ateno/core/providers/theme_provider.dart';
import 'package:ateno/core/utils/constants.dart';
import 'package:ateno/shared/theme/app_colors.dart';
import 'package:ateno/shared/theme/app_theme.dart';
import 'package:ateno/shared/theme/ateno_tokens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('ThemeSettings persistence', () {
    test('defaults motion to reduced when system reduce-motion is enabled', () {
      final reduced = ThemeSettings.defaultForSystem(systemReduceMotion: true);
      final full = ThemeSettings.defaultForSystem(systemReduceMotion: false);
      expect(reduced.motion, MotionPreference.reduced);
      expect(full.motion, MotionPreference.full);
    });

    test('ThemeSettingsNotifier loads defaults and persists all fields', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final notifier = ThemeSettingsNotifier(
        systemReduceMotionReader: () => false,
      );
      await notifier.load(prefs: prefs);
      expect(notifier.state, const ThemeSettings());

      await notifier.setThemeMode(AppThemePreference.amoled);
      await notifier.setAccentPalette(AtenoAccentPalette.emerald);
      await notifier.setUseDynamicColor(true);
      await notifier.setCornerStyle(AtenoCornerStyle.soft);
      await notifier.setCardStyle(AtenoCardStyle.glass);
      await notifier.setDensity(AtenoDensity.compact);
      await notifier.setMotion(MotionPreference.reduced);

      final reloaded = ThemeSettingsNotifier(
        systemReduceMotionReader: () => false,
      );
      await reloaded.load(prefs: prefs);

      expect(reloaded.state.themeMode, AppThemePreference.amoled);
      expect(reloaded.state.accentPalette, AtenoAccentPalette.emerald);
      expect(reloaded.state.useDynamicColor, isTrue);
      expect(reloaded.state.cornerStyle, AtenoCornerStyle.soft);
      expect(reloaded.state.cardStyle, AtenoCardStyle.glass);
      expect(reloaded.state.density, AtenoDensity.compact);
      expect(reloaded.state.motion, MotionPreference.reduced);

      await reloaded.reset();
      expect(reloaded.state, const ThemeSettings());
      expect(prefs.getString(prefThemeMode), isNull);
      expect(prefs.getString(prefMotionMode), isNull);
    });

    test('themeModeProvider stays synchronized with themeSettingsProvider', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Keep both providers mounted as widgets do via ref.watch.
      final sub1 = container.listen(themeSettingsProvider, (_, _) {});
      final sub2 = container.listen(themeModeProvider, (_, _) {});
      addTearDown(sub1.close);
      addTearDown(sub2.close);

      await container.read(themeSettingsProvider.notifier).load();
      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(AppThemePreference.dark);

      expect(
        container.read(themeSettingsProvider).themeMode,
        AppThemePreference.dark,
      );
      expect(container.read(themeModeProvider), AppThemePreference.dark);

      await container
          .read(themeSettingsProvider.notifier)
          .setThemeMode(AppThemePreference.amoled);
      expect(container.read(themeModeProvider), AppThemePreference.amoled);
    });
  });

  group('AtenoTokens resolution per mode', () {
    test('defines 8 distinct accent palettes with hex strings', () {
      expect(AtenoAccentPalette.values.length, 8);
      final hexes = AtenoAccentPalette.values.map((p) => p.hex).toSet();
      expect(hexes.length, 8);
    });

    test('resolves light, dark, and AMOLED surfaces and shadows', () {
      final light = AtenoTokens.resolve(mode: AppColorMode.light);
      final dark = AtenoTokens.resolve(mode: AppColorMode.dark);
      final amoled = AtenoTokens.resolve(mode: AppColorMode.amoled);

      expect(light.surface, const Color(0xFFF8FAFC));
      expect(dark.surface, const Color(0xFF0F172A));
      expect(amoled.surface, const Color(0xFF000000));
      expect(amoled.cardShadow, isEmpty);
      expect(light.cardShadow, isNotEmpty);
      expect(amoled.textPrimary, const Color(0xFFFFFFFF));
    });

    test('exposes motion durations 150/250/400ms and Inter tabular typography', () {
      final tokens = AtenoTokens.resolve(
        mode: AppColorMode.light,
        settings: const ThemeSettings(
          accentPalette: AtenoAccentPalette.rose,
          cornerStyle: AtenoCornerStyle.soft,
          density: AtenoDensity.compact,
        ),
      );

      expect(tokens.motion.fast, const Duration(milliseconds: 150));
      expect(tokens.motion.medium, const Duration(milliseconds: 250));
      expect(tokens.motion.slow, const Duration(milliseconds: 400));
      expect(tokens.primary, AtenoAccentPalette.rose.primary);
      expect(tokens.radius.md, 20);
      expect(tokens.spacing.cardPadding, 12);
      expect(tokens.typography.displayLarge.fontFamily, 'Inter');
      expect(
        tokens.typography.statLarge.fontFeatures,
        AtenoTypography.tabularFeatures,
      );
    });

    test('AppTheme attaches AtenoTokens and syncs AppColors shim', () {
      const settings = ThemeSettings(accentPalette: AtenoAccentPalette.indigo);
      final theme = AppTheme.build(mode: AppColorMode.amoled, settings: settings);
      final ext = theme.extension<AtenoTokens>();

      expect(ext, isNotNull);
      expect(ext!.primary, AtenoAccentPalette.indigo.primary);

      AppColors.syncFromTokens(ext, settings: settings);
      expect(AppColors.primary, AtenoAccentPalette.indigo.primary);
      expect(AppColors.surface, const Color(0xFF000000));

      AppColors.setMode(AppColorMode.light);
      expect(AppColors.surface, const Color(0xFFF8FAFC));
    });
  });
}
