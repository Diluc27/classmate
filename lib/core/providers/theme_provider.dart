import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/theme/theme_settings.dart';
import '../utils/constants.dart';

export '../../shared/theme/theme_settings.dart';

final themeSettingsProvider =
    StateNotifierProvider<ThemeSettingsNotifier, ThemeSettings>(
      (ref) => ThemeSettingsNotifier()..load(),
    );

final themeModeProvider =
    StateNotifierProvider<ThemeModeNotifier, AppThemePreference>((ref) {
      final mode = ref.watch(
        themeSettingsProvider.select((s) => s.themeMode),
      );
      return ThemeModeNotifier(ref, initialMode: mode);
    });

class ThemeSettingsNotifier extends StateNotifier<ThemeSettings> {
  final bool Function() _systemReduceMotionReader;
  int _mutationVersion = 0;

  ThemeSettingsNotifier({bool Function()? systemReduceMotionReader})
    : _systemReduceMotionReader =
          systemReduceMotionReader ?? _defaultSystemReduceMotion,
      super(
        ThemeSettings.defaultForSystem(
          systemReduceMotion:
              (systemReduceMotionReader ?? _defaultSystemReduceMotion)(),
        ),
      );

  static bool _defaultSystemReduceMotion() {
    return PlatformDispatcher.instance.accessibilityFeatures.disableAnimations;
  }

  Future<void> load({SharedPreferences? prefs}) async {
    final versionAtStart = _mutationVersion;
    final p = prefs ?? await SharedPreferences.getInstance();
    if (_mutationVersion != versionAtStart) return;
    final storedMotion = p.getString(prefMotionMode);
    final systemReduced = _systemReduceMotionReader();
    state = ThemeSettings(
      themeMode: themePreferenceFromName(p.getString(prefThemeMode)),
      accentPalette: AtenoAccentPalette.fromName(
        p.getString(prefAccentPalette),
      ),
      useDynamicColor: p.getBool(prefUseDynamicColor) ?? false,
      cornerStyle: AtenoCornerStyle.fromName(p.getString(prefCornerStyle)),
      cardStyle: AtenoCardStyle.fromName(p.getString(prefCardStyle)),
      density: AtenoDensity.fromName(p.getString(prefDensity)),
      motion: storedMotion == null
          ? (systemReduced ? MotionPreference.reduced : MotionPreference.full)
          : MotionPreference.fromName(storedMotion),
    );
  }

  Future<void> setThemeMode(AppThemePreference preference) async {
    _mutationVersion++;
    state = state.copyWith(themeMode: preference);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefThemeMode, preference.name);
  }

  Future<void> setAccentPalette(AtenoAccentPalette palette) async {
    _mutationVersion++;
    state = state.copyWith(accentPalette: palette);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefAccentPalette, palette.name);
  }

  Future<void> setUseDynamicColor(bool enabled) async {
    _mutationVersion++;
    state = state.copyWith(useDynamicColor: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefUseDynamicColor, enabled);
  }

  Future<void> setCornerStyle(AtenoCornerStyle style) async {
    _mutationVersion++;
    state = state.copyWith(cornerStyle: style);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefCornerStyle, style.name);
  }

  Future<void> setCardStyle(AtenoCardStyle style) async {
    _mutationVersion++;
    state = state.copyWith(cardStyle: style);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefCardStyle, style.name);
  }

  Future<void> setDensity(AtenoDensity density) async {
    _mutationVersion++;
    state = state.copyWith(density: density);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefDensity, density.name);
  }

  Future<void> setMotion(MotionPreference motion) async {
    _mutationVersion++;
    state = state.copyWith(motion: motion);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefMotionMode, motion.name);
  }

  Future<void> reset() async {
    _mutationVersion++;
    final defaults = ThemeSettings.defaultForSystem(
      systemReduceMotion: _systemReduceMotionReader(),
    );
    state = defaults;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefThemeMode);
    await prefs.remove(prefAccentPalette);
    await prefs.remove(prefUseDynamicColor);
    await prefs.remove(prefCornerStyle);
    await prefs.remove(prefCardStyle);
    await prefs.remove(prefDensity);
    await prefs.remove(prefMotionMode);
  }
}

class ThemeModeNotifier extends StateNotifier<AppThemePreference> {
  final Ref _ref;

  ThemeModeNotifier(this._ref, {AppThemePreference? initialMode})
    : super(initialMode ?? _ref.read(themeSettingsProvider).themeMode);

  Future<void> load() => _ref.read(themeSettingsProvider.notifier).load();

  Future<void> setThemeMode(AppThemePreference preference) {
    state = preference;
    return _ref.read(themeSettingsProvider.notifier).setThemeMode(preference);
  }
}
