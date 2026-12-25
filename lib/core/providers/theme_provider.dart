import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/theme/theme_settings.dart';
import '../utils/constants.dart';

export '../../shared/theme/theme_settings.dart';

/// Optional synchronously preloaded [ThemeSettings] injected by `main()`
/// so the very first Flutter frame matches the saved theme without flash.
final preloadedThemeSettingsProvider = Provider<ThemeSettings?>((ref) => null);

final themeSettingsProvider =
    StateNotifierProvider<ThemeSettingsNotifier, ThemeSettings>((ref) {
      final preloaded = ref.watch(preloadedThemeSettingsProvider);
      final notifier = ThemeSettingsNotifier(initialSettings: preloaded);
      if (preloaded == null) {
        notifier.load();
      }
      return notifier;
    });

final themeModeProvider =
    StateNotifierProvider<ThemeModeNotifier, AppThemePreference>((ref) {
      final mode = ref.watch(themeSettingsProvider.select((s) => s.themeMode));
      return ThemeModeNotifier(ref, initialMode: mode);
    });

class ThemeSettingsNotifier extends StateNotifier<ThemeSettings> {
  final bool Function() _systemReduceMotionReader;
  int _mutationVersion = 0;

  ThemeSettingsNotifier({
    bool Function()? systemReduceMotionReader,
    ThemeSettings? initialSettings,
  }) : _systemReduceMotionReader =
           systemReduceMotionReader ?? _defaultSystemReduceMotion,
       super(
         initialSettings ??
             ThemeSettings.defaultForSystem(
               systemReduceMotion:
                   (systemReduceMotionReader ?? _defaultSystemReduceMotion)(),
             ),
       );

  static bool _defaultSystemReduceMotion() {
    return PlatformDispatcher
            .instance
            .accessibilityFeatures
            .disableAnimations ||
        PlatformDispatcher.instance.accessibilityFeatures.reduceMotion;
  }

  /// Synchronously parses [ThemeSettings] from an already-resolved
  /// [SharedPreferences] instance.
  static ThemeSettings readFromPrefs(
    SharedPreferences prefs, {
    bool? systemReduceMotion,
  }) {
    final storedMotion = prefs.getString(prefMotionMode);
    final systemReduced = systemReduceMotion ?? _defaultSystemReduceMotion();
    return ThemeSettings(
      themeMode: themePreferenceFromName(prefs.getString(prefThemeMode)),
      accentPalette: AtenoAccentPalette.fromName(
        prefs.getString(prefAccentPalette),
      ),
      useDynamicColor: prefs.getBool(prefUseDynamicColor) ?? false,
      cornerStyle: AtenoCornerStyle.fromName(prefs.getString(prefCornerStyle)),
      cardStyle: AtenoCardStyle.fromName(prefs.getString(prefCardStyle)),
      density: AtenoDensity.fromName(prefs.getString(prefDensity)),
      motion: storedMotion == null
          ? (systemReduced ? MotionPreference.reduced : MotionPreference.full)
          : MotionPreference.fromName(storedMotion),
    );
  }

  Future<void> load({SharedPreferences? prefs}) async {
    final versionAtStart = _mutationVersion;
    final p = prefs ?? await SharedPreferences.getInstance();
    if (_mutationVersion != versionAtStart) return;
    state = readFromPrefs(p, systemReduceMotion: _systemReduceMotionReader());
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
