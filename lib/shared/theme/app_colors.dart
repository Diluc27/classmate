import 'package:flutter/material.dart';

import 'ateno_tokens.dart';
import 'theme_settings.dart';

enum AppColorMode { light, dark, amoled }

/// Thin compatibility shim over [AtenoTokens] so existing screens continue to
/// compile while migrating one PR at a time. Deleted at the end of Phase 4.
class AppColors {
  static AppColorMode _mode = AppColorMode.light;
  static ThemeSettings _settings = const ThemeSettings();
  static AtenoTokens _tokens = AtenoTokens.resolve(
    mode: AppColorMode.light,
    settings: const ThemeSettings(),
  );

  static Color get primary => _tokens.primary;
  static Color get primaryLight => _tokens.primaryLight;
  static Color get accent => _tokens.accent;
  static Color get success => _tokens.success;
  static Color get warning => _tokens.warning;
  static Color get danger => _tokens.danger;

  static void setMode(AppColorMode mode) {
    _mode = mode;
    _tokens = AtenoTokens.resolve(mode: mode, settings: _settings);
  }

  static void syncFromTokens(AtenoTokens tokens, {ThemeSettings? settings}) {
    _mode = tokens.mode;
    if (settings != null) {
      _settings = settings;
    }
    _tokens = tokens;
  }

  static Color get surface => _tokens.surface;
  static Color get surfaceCard => _tokens.surfaceCard;
  static Color get surfaceElevated => _tokens.surfaceElevated;
  static Color get textPrimary => _tokens.textPrimary;
  static Color get textMuted => _tokens.textMuted;
  static Color get border => _tokens.border;

  /// Premium gradient for headers and hero sections
  static LinearGradient get primaryGradient => _tokens.primaryGradient;

  /// Subtle card gradient for premium feel
  static LinearGradient get cardGradient => _tokens.cardGradient;

  /// Premium shadow for elevated elements
  static List<BoxShadow> get premiumShadow => _tokens.elevatedShadow;

  /// Subtle shadow for cards
  static List<BoxShadow> get cardShadow => _tokens.cardShadow;

  static AppColorMode get currentMode => _mode;
}
