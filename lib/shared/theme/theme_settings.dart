// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// App-level color mode preference.
enum AppThemePreference { system, light, dark, amoled }

/// Eight curated accent palettes for Ateno.
enum AtenoAccentPalette {
  cobalt(
    label: 'Cobalt',
    hex: '#2563EB',
    primary: Color(0xFF2563EB),
    secondary: Color(0xFF7C3AED),
    light: Color(0xFF60A5FA),
  ),
  indigo(
    label: 'Indigo',
    hex: '#4F46E5',
    primary: Color(0xFF4F46E5),
    secondary: Color(0xFF8B5CF6),
    light: Color(0xFF818CF8),
  ),
  violet(
    label: 'Violet',
    hex: '#7C3AED',
    primary: Color(0xFF7C3AED),
    secondary: Color(0xFFEC4899),
    light: Color(0xFFA78BFA),
  ),
  emerald(
    label: 'Emerald',
    hex: '#059669',
    primary: Color(0xFF059669),
    secondary: Color(0xFF0D9488),
    light: Color(0xFF34D399),
  ),
  cyan(
    label: 'Cyan',
    hex: '#0891B2',
    primary: Color(0xFF0891B2),
    secondary: Color(0xFF2563EB),
    light: Color(0xFF22D3EE),
  ),
  amber(
    label: 'Amber',
    hex: '#D97706',
    primary: Color(0xFFD97706),
    secondary: Color(0xFFEA580C),
    light: Color(0xFFFBBF24),
  ),
  rose(
    label: 'Rose',
    hex: '#E11D48',
    primary: Color(0xFFE11D48),
    secondary: Color(0xFF9333EA),
    light: Color(0xFFFB7185),
  ),
  slate(
    label: 'Slate',
    hex: '#475569',
    primary: Color(0xFF475569),
    secondary: Color(0xFF2563EB),
    light: Color(0xFF94A3B8),
  );

  final String label;
  final String hex;
  final Color primary;
  final Color secondary;
  final Color light;

  const AtenoAccentPalette({
    required this.label,
    required this.hex,
    required this.primary,
    required this.secondary,
    required this.light,
  });

  static AtenoAccentPalette fromName(String? name) {
    for (final value in AtenoAccentPalette.values) {
      if (value.name == name) return value;
    }
    return AtenoAccentPalette.cobalt;
  }
}

/// Three corner radius presets.
enum AtenoCornerStyle {
  compact('Compact'),
  standard('Standard'),
  soft('Soft');

  final String label;
  const AtenoCornerStyle(this.label);

  static AtenoCornerStyle fromName(String? name) {
    for (final value in AtenoCornerStyle.values) {
      if (value.name == name) return value;
    }
    return AtenoCornerStyle.standard;
  }
}

/// Surface treatment for cards.
enum AtenoCardStyle {
  flat('Flat'),
  tonal('Tonal'),
  glass('Glass');

  final String label;
  const AtenoCardStyle(this.label);

  static AtenoCardStyle fromName(String? name) {
    for (final value in AtenoCardStyle.values) {
      if (value.name == name) return value;
    }
    return AtenoCardStyle.tonal;
  }
}

/// Layout spacing density.
enum AtenoDensity {
  compact('Compact'),
  comfortable('Comfortable');

  final String label;
  const AtenoDensity(this.label);

  static AtenoDensity fromName(String? name) {
    for (final value in AtenoDensity.values) {
      if (value.name == name) return value;
    }
    return AtenoDensity.comfortable;
  }
}

/// Motion level preference.
enum MotionPreference {
  full('Full'),
  reduced('Reduced'),
  off('Off');

  final String label;
  const MotionPreference(this.label);

  static MotionPreference fromName(String? name) {
    for (final value in MotionPreference.values) {
      if (value.name == name) return value;
    }
    return MotionPreference.full;
  }
}

/// Immutable appearance & motion configuration persisted in SharedPreferences.
@immutable
class ThemeSettings {
  final AppThemePreference themeMode;
  final AtenoAccentPalette accentPalette;
  final bool useDynamicColor;
  final AtenoCornerStyle cornerStyle;
  final AtenoCardStyle cardStyle;
  final AtenoDensity density;
  final MotionPreference motion;

  const ThemeSettings({
    this.themeMode = AppThemePreference.system,
    this.accentPalette = AtenoAccentPalette.cobalt,
    this.useDynamicColor = false,
    this.cornerStyle = AtenoCornerStyle.standard,
    this.cardStyle = AtenoCardStyle.tonal,
    this.density = AtenoDensity.comfortable,
    this.motion = MotionPreference.full,
  });

  /// Creates defaults taking the OS reduce-motion preference into account.
  factory ThemeSettings.defaultForSystem({bool systemReduceMotion = false}) {
    return ThemeSettings(
      motion: systemReduceMotion
          ? MotionPreference.reduced
          : MotionPreference.full,
    );
  }

  /// Resolves the effective motion level by intersecting the user's in-app
  /// setting with the system accessibility reduce-motion flag.
  MotionPreference effectiveMotion(BuildContext context) {
    if (motion == MotionPreference.off) return MotionPreference.off;
    final systemDisable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (systemDisable || motion == MotionPreference.reduced) {
      return MotionPreference.reduced;
    }
    return MotionPreference.full;
  }

  ThemeSettings copyWith({
    AppThemePreference? themeMode,
    AtenoAccentPalette? accentPalette,
    bool? useDynamicColor,
    AtenoCornerStyle? cornerStyle,
    AtenoCardStyle? cardStyle,
    AtenoDensity? density,
    MotionPreference? motion,
  }) {
    return ThemeSettings(
      themeMode: themeMode ?? this.themeMode,
      accentPalette: accentPalette ?? this.accentPalette,
      useDynamicColor: useDynamicColor ?? this.useDynamicColor,
      cornerStyle: cornerStyle ?? this.cornerStyle,
      cardStyle: cardStyle ?? this.cardStyle,
      density: density ?? this.density,
      motion: motion ?? this.motion,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ThemeSettings &&
            other.themeMode == themeMode &&
            other.accentPalette == accentPalette &&
            other.useDynamicColor == useDynamicColor &&
            other.cornerStyle == cornerStyle &&
            other.cardStyle == cardStyle &&
            other.density == density &&
            other.motion == motion;
  }

  @override
  int get hashCode => Object.hash(
    themeMode,
    accentPalette,
    useDynamicColor,
    cornerStyle,
    cardStyle,
    density,
    motion,
  );
}

AppThemePreference themePreferenceFromName(String? name) {
  return switch (name) {
    'light' => AppThemePreference.light,
    'dark' => AppThemePreference.dark,
    'amoled' => AppThemePreference.amoled,
    _ => AppThemePreference.system,
  };
}

ThemeMode flutterThemeMode(AppThemePreference preference) {
  return switch (preference) {
    AppThemePreference.light => ThemeMode.light,
    AppThemePreference.dark => ThemeMode.dark,
    AppThemePreference.amoled => ThemeMode.dark,
    AppThemePreference.system => ThemeMode.system,
  };
}

String themeModeLabel(AppThemePreference preference) {
  return switch (preference) {
    AppThemePreference.light => 'Light',
    AppThemePreference.dark => 'Dark',
    AppThemePreference.amoled => 'AMOLED black',
    AppThemePreference.system => 'System default',
  };
}

String motionPreferenceLabel(MotionPreference preference) => preference.label;
