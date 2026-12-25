import 'dart:ui' show FontFeature, lerpDouble;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'theme_settings.dart';

/// Spacing scale and density-aware layout measurements.
@immutable
class AtenoSpacing {
  final double xxs;
  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;
  final double xxl;
  final double cardPadding;
  final double listGap;
  final double sectionGap;

  const AtenoSpacing({
    this.xxs = 4,
    this.xs = 8,
    this.sm = 12,
    this.md = 16,
    this.lg = 20,
    this.xl = 24,
    this.xxl = 32,
    this.cardPadding = 16,
    this.listGap = 10,
    this.sectionGap = 24,
  });

  factory AtenoSpacing.forDensity(AtenoDensity density) {
    return switch (density) {
      AtenoDensity.compact => const AtenoSpacing(
        cardPadding: 12,
        listGap: 8,
        sectionGap: 18,
      ),
      AtenoDensity.comfortable => const AtenoSpacing(
        cardPadding: 16,
        listGap: 10,
        sectionGap: 24,
      ),
    };
  }

  AtenoSpacing lerp(AtenoSpacing other, double t) {
    return AtenoSpacing(
      xxs: lerpDouble(xxs, other.xxs, t) ?? xxs,
      xs: lerpDouble(xs, other.xs, t) ?? xs,
      sm: lerpDouble(sm, other.sm, t) ?? sm,
      md: lerpDouble(md, other.md, t) ?? md,
      lg: lerpDouble(lg, other.lg, t) ?? lg,
      xl: lerpDouble(xl, other.xl, t) ?? xl,
      xxl: lerpDouble(xxl, other.xxl, t) ?? xxl,
      cardPadding: lerpDouble(cardPadding, other.cardPadding, t) ?? cardPadding,
      listGap: lerpDouble(listGap, other.listGap, t) ?? listGap,
      sectionGap: lerpDouble(sectionGap, other.sectionGap, t) ?? sectionGap,
    );
  }
}

/// Radius scale driven by [AtenoCornerStyle].
@immutable
class AtenoRadius {
  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;
  final double pill;

  const AtenoRadius({
    this.xs = 8,
    this.sm = 12,
    this.md = 16,
    this.lg = 20,
    this.xl = 24,
    this.pill = 999,
  });

  factory AtenoRadius.forStyle(AtenoCornerStyle style) {
    return switch (style) {
      AtenoCornerStyle.compact => const AtenoRadius(
        xs: 6,
        sm: 8,
        md: 12,
        lg: 16,
        xl: 20,
      ),
      AtenoCornerStyle.standard => const AtenoRadius(
        xs: 8,
        sm: 12,
        md: 16,
        lg: 20,
        xl: 24,
      ),
      AtenoCornerStyle.soft => const AtenoRadius(
        xs: 10,
        sm: 14,
        md: 20,
        lg: 24,
        xl: 28,
      ),
    };
  }

  AtenoRadius lerp(AtenoRadius other, double t) {
    return AtenoRadius(
      xs: lerpDouble(xs, other.xs, t) ?? xs,
      sm: lerpDouble(sm, other.sm, t) ?? sm,
      md: lerpDouble(md, other.md, t) ?? md,
      lg: lerpDouble(lg, other.lg, t) ?? lg,
      xl: lerpDouble(xl, other.xl, t) ?? xl,
      pill: lerpDouble(pill, other.pill, t) ?? pill,
    );
  }
}

/// Motion timing, curves, spring physics, and reduce-motion resolution.
@immutable
class AtenoMotionTokens {
  final Duration fast;
  final Duration medium;
  final Duration slow;
  final Curve emphasized;
  final Curve emphasizedDecelerate;
  final Curve emphasizedAccelerate;
  final SpringDescription spring;
  final MotionPreference preference;

  const AtenoMotionTokens({
    this.fast = const Duration(milliseconds: 150),
    this.medium = const Duration(milliseconds: 250),
    this.slow = const Duration(milliseconds: 400),
    this.emphasized = const Cubic(0.2, 0.0, 0.0, 1.0),
    this.emphasizedDecelerate = const Cubic(0.05, 0.7, 0.1, 1.0),
    this.emphasizedAccelerate = const Cubic(0.3, 0.0, 0.8, 0.15),
    this.spring = const SpringDescription(
      mass: 1.0,
      stiffness: 360.0,
      damping: 28.0,
    ),
    this.preference = MotionPreference.full,
  });

  /// Resolves motion level from both [BuildContext] system accessibility flags
  /// and the user's [preference].
  static MotionPreference resolveEffective(
    BuildContext context, {
    MotionPreference? overridePreference,
  }) {
    final pref =
        overridePreference ??
        AtenoTokens.maybeOf(context)?.motion.preference ??
        MotionPreference.full;
    if (pref == MotionPreference.off) return MotionPreference.off;
    final systemDisable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (systemDisable || pref == MotionPreference.reduced) {
      return MotionPreference.reduced;
    }
    return MotionPreference.full;
  }

  /// Effective duration respecting both system reduce-motion and app preference.
  Duration resolveDuration(BuildContext context, Duration base) {
    return switch (resolveEffective(context, overridePreference: preference)) {
      MotionPreference.off => Duration.zero,
      MotionPreference.reduced => fast,
      MotionPreference.full => base,
    };
  }

  /// Effective curve respecting reduce-motion.
  Curve resolveCurve(BuildContext context, [Curve? base]) {
    return switch (resolveEffective(context, overridePreference: preference)) {
      MotionPreference.off => Curves.linear,
      MotionPreference.reduced => Curves.easeOut,
      MotionPreference.full => base ?? emphasizedDecelerate,
    };
  }
}

/// Inter typography scale with tabular figures for numeric readouts.
@immutable
class AtenoTypography {
  static const String fontFamily = 'Inter';
  static const List<FontFeature> tabularFeatures = [
    FontFeature.tabularFigures(),
  ];

  final TextStyle displayLarge;
  final TextStyle headlineMedium;
  final TextStyle titleLarge;
  final TextStyle titleMedium;
  final TextStyle bodyLarge;
  final TextStyle bodyMedium;
  final TextStyle labelLarge;
  final TextStyle labelSmall;
  final TextStyle statLarge;
  final TextStyle statMedium;
  final TextStyle statSmall;

  const AtenoTypography({
    required this.displayLarge,
    required this.headlineMedium,
    required this.titleLarge,
    required this.titleMedium,
    required this.bodyLarge,
    required this.bodyMedium,
    required this.labelLarge,
    required this.labelSmall,
    required this.statLarge,
    required this.statMedium,
    required this.statSmall,
  });

  factory AtenoTypography.forColors({
    required Color primaryText,
    required Color mutedText,
  }) {
    TextStyle base({
      required double size,
      required FontWeight weight,
      required Color color,
      double? height,
      double? letterSpacing,
      bool tabular = false,
    }) {
      return TextStyle(
        fontFamily: fontFamily,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        fontFeatures: tabular ? tabularFeatures : null,
      );
    }

    return AtenoTypography(
      displayLarge: base(
        size: 32,
        weight: FontWeight.w700,
        color: primaryText,
        height: 1.15,
        letterSpacing: -0.6,
      ),
      headlineMedium: base(
        size: 24,
        weight: FontWeight.w700,
        color: primaryText,
        height: 1.2,
        letterSpacing: -0.4,
      ),
      titleLarge: base(
        size: 20,
        weight: FontWeight.w700,
        color: primaryText,
        height: 1.25,
        letterSpacing: -0.2,
      ),
      titleMedium: base(
        size: 16,
        weight: FontWeight.w600,
        color: primaryText,
        height: 1.3,
        letterSpacing: -0.1,
      ),
      bodyLarge: base(
        size: 15,
        weight: FontWeight.w400,
        color: primaryText,
        height: 1.45,
      ),
      bodyMedium: base(
        size: 14,
        weight: FontWeight.w400,
        color: mutedText,
        height: 1.45,
      ),
      labelLarge: base(
        size: 13,
        weight: FontWeight.w600,
        color: primaryText,
        height: 1.3,
        letterSpacing: 0.1,
      ),
      labelSmall: base(
        size: 11,
        weight: FontWeight.w600,
        color: mutedText,
        height: 1.2,
        letterSpacing: 0.6,
      ),
      statLarge: base(
        size: 28,
        weight: FontWeight.w700,
        color: primaryText,
        height: 1.1,
        letterSpacing: -0.5,
        tabular: true,
      ),
      statMedium: base(
        size: 18,
        weight: FontWeight.w700,
        color: primaryText,
        height: 1.2,
        letterSpacing: -0.2,
        tabular: true,
      ),
      statSmall: base(
        size: 13,
        weight: FontWeight.w600,
        color: primaryText,
        height: 1.2,
        tabular: true,
      ),
    );
  }

  TextTheme toTextTheme() {
    return TextTheme(
      displayLarge: displayLarge,
      headlineMedium: headlineMedium,
      titleLarge: titleLarge,
      titleMedium: titleMedium,
      bodyLarge: bodyLarge,
      bodyMedium: bodyMedium,
      labelLarge: labelLarge,
      labelSmall: labelSmall,
    );
  }
}

/// Complete design system tokens attached to [ThemeData] as a [ThemeExtension].
@immutable
class AtenoTokens extends ThemeExtension<AtenoTokens> {
  final AppColorMode mode;
  final Color primary;
  final Color primaryLight;
  final Color onPrimary;
  final Color accent;
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;
  final Color surface;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color surfaceTonal;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color border;
  final Color borderSubtle;
  final Color glassBackground;
  final Color glassBorder;
  final Color scrim;
  final LinearGradient primaryGradient;
  final LinearGradient cardGradient;
  final LinearGradient glassGradient;
  final List<BoxShadow> cardShadow;
  final List<BoxShadow> elevatedShadow;
  final double glassBlurSigma;
  final AtenoCardStyle defaultCardStyle;
  final AtenoSpacing spacing;
  final AtenoRadius radius;
  final AtenoMotionTokens motion;
  final AtenoTypography typography;

  const AtenoTokens({
    required this.mode,
    required this.primary,
    required this.primaryLight,
    required this.onPrimary,
    required this.accent,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.surface,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.surfaceTonal,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.border,
    required this.borderSubtle,
    required this.glassBackground,
    required this.glassBorder,
    required this.scrim,
    required this.primaryGradient,
    required this.cardGradient,
    required this.glassGradient,
    required this.cardShadow,
    required this.elevatedShadow,
    required this.glassBlurSigma,
    required this.defaultCardStyle,
    required this.spacing,
    required this.radius,
    required this.motion,
    required this.typography,
  });

  /// Convenience accessor; falls back to light defaults if not attached.
  static AtenoTokens of(BuildContext context) {
    return maybeOf(context) ??
        AtenoTokens.resolve(
          mode: Theme.of(context).brightness == Brightness.dark
              ? AppColorMode.dark
              : AppColorMode.light,
        );
  }

  static AtenoTokens? maybeOf(BuildContext context) {
    return Theme.of(context).extension<AtenoTokens>();
  }

  /// Resolves the complete token set for a given [AppColorMode] and [ThemeSettings].
  factory AtenoTokens.resolve({
    required AppColorMode mode,
    ThemeSettings settings = const ThemeSettings(),
  }) {
    final palette = settings.accentPalette;
    final primary = palette.primary;
    final primaryLight = palette.light;
    final accent = palette.secondary;

    final isLight = mode == AppColorMode.light;
    final isAmoled = mode == AppColorMode.amoled;

    const success = Color(0xFF16A34A);
    const warning = Color(0xFFF59E0B);
    const danger = Color(0xFFDC2626);

    final surface = isAmoled
        ? const Color(0xFF000000)
        : (isLight ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A));
    final surfaceCard = isAmoled
        ? const Color(0xFF08080A)
        : (isLight ? const Color(0xFFFFFFFF) : const Color(0xFF1E293B));
    final surfaceElevated = isAmoled
        ? const Color(0xFF121216)
        : (isLight ? const Color(0xFFF1F5F9) : const Color(0xFF253349));
    final surfaceTonal = Color.alphaBlend(
      primary.withValues(alpha: isLight ? 0.045 : (isAmoled ? 0.08 : 0.1)),
      surfaceCard,
    );

    final textPrimary = isAmoled
        ? const Color(0xFFFFFFFF)
        : (isLight ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC));
    final textSecondary = isAmoled
        ? const Color(0xFFE5E7EB)
        : (isLight ? const Color(0xFF334155) : const Color(0xFFCBD5E1));
    final textMuted = isAmoled
        ? const Color(0xFFD1D5DB)
        : (isLight ? const Color(0xFF64748B) : const Color(0xFF94A3B8));

    final border = isAmoled
        ? const Color(0xFF2E2E36)
        : (isLight ? const Color(0xFFE2E8F0) : const Color(0xFF334155));
    final borderSubtle = border.withValues(alpha: isLight ? 0.55 : 0.65);

    final glassBackground = isAmoled
        ? const Color(0xFF101014).withValues(alpha: 0.72)
        : (isLight
            ? Colors.white.withValues(alpha: 0.74)
            : const Color(0xFF1E293B).withValues(alpha: 0.72));
    final glassBorder = isLight
        ? Colors.white.withValues(alpha: 0.65)
        : Colors.white.withValues(alpha: isAmoled ? 0.14 : 0.12);

    final cardShadow = isAmoled
        ? const <BoxShadow>[]
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: isLight ? 0.04 : 0.22),
              blurRadius: 14,
              offset: const Offset(0, 3),
              spreadRadius: -2,
            ),
          ];

    final elevatedShadow = isAmoled
        ? const <BoxShadow>[]
        : [
            BoxShadow(
              color: primary.withValues(alpha: isLight ? 0.1 : 0.18),
              blurRadius: 22,
              offset: const Offset(0, 6),
              spreadRadius: -3,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isLight ? 0.05 : 0.3),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ];

    return AtenoTokens(
      mode: mode,
      primary: primary,
      primaryLight: primaryLight,
      onPrimary: Colors.white,
      accent: accent,
      success: success,
      successSoft: success.withValues(alpha: isLight ? 0.12 : 0.18),
      warning: warning,
      warningSoft: warning.withValues(alpha: isLight ? 0.14 : 0.2),
      danger: danger,
      dangerSoft: danger.withValues(alpha: isLight ? 0.12 : 0.18),
      surface: surface,
      surfaceCard: surfaceCard,
      surfaceElevated: surfaceElevated,
      surfaceTonal: surfaceTonal,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textMuted: textMuted,
      border: border,
      borderSubtle: borderSubtle,
      glassBackground: glassBackground,
      glassBorder: glassBorder,
      scrim: Colors.black.withValues(alpha: isLight ? 0.32 : 0.56),
      primaryGradient: LinearGradient(
        colors: [primary, accent],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      cardGradient: LinearGradient(
        colors: [
          surfaceCard,
          isLight
              ? Color.alphaBlend(primary.withValues(alpha: 0.03), surfaceCard)
              : surfaceCard.withValues(alpha: 0.85),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      glassGradient: LinearGradient(
        colors: [
          glassBackground,
          glassBackground.withValues(alpha: isLight ? 0.55 : 0.45),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      cardShadow: cardShadow,
      elevatedShadow: elevatedShadow,
      glassBlurSigma: 14,
      defaultCardStyle: settings.cardStyle,
      spacing: AtenoSpacing.forDensity(settings.density),
      radius: AtenoRadius.forStyle(settings.cornerStyle),
      motion: AtenoMotionTokens(preference: settings.motion),
      typography: AtenoTypography.forColors(
        primaryText: textPrimary,
        mutedText: textMuted,
      ),
    );
  }

  @override
  AtenoTokens copyWith({
    AppColorMode? mode,
    Color? primary,
    Color? primaryLight,
    Color? onPrimary,
    Color? accent,
    Color? success,
    Color? successSoft,
    Color? warning,
    Color? warningSoft,
    Color? danger,
    Color? dangerSoft,
    Color? surface,
    Color? surfaceCard,
    Color? surfaceElevated,
    Color? surfaceTonal,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? border,
    Color? borderSubtle,
    Color? glassBackground,
    Color? glassBorder,
    Color? scrim,
    LinearGradient? primaryGradient,
    LinearGradient? cardGradient,
    LinearGradient? glassGradient,
    List<BoxShadow>? cardShadow,
    List<BoxShadow>? elevatedShadow,
    double? glassBlurSigma,
    AtenoCardStyle? defaultCardStyle,
    AtenoSpacing? spacing,
    AtenoRadius? radius,
    AtenoMotionTokens? motion,
    AtenoTypography? typography,
  }) {
    return AtenoTokens(
      mode: mode ?? this.mode,
      primary: primary ?? this.primary,
      primaryLight: primaryLight ?? this.primaryLight,
      onPrimary: onPrimary ?? this.onPrimary,
      accent: accent ?? this.accent,
      success: success ?? this.success,
      successSoft: successSoft ?? this.successSoft,
      warning: warning ?? this.warning,
      warningSoft: warningSoft ?? this.warningSoft,
      danger: danger ?? this.danger,
      dangerSoft: dangerSoft ?? this.dangerSoft,
      surface: surface ?? this.surface,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceTonal: surfaceTonal ?? this.surfaceTonal,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      border: border ?? this.border,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      glassBackground: glassBackground ?? this.glassBackground,
      glassBorder: glassBorder ?? this.glassBorder,
      scrim: scrim ?? this.scrim,
      primaryGradient: primaryGradient ?? this.primaryGradient,
      cardGradient: cardGradient ?? this.cardGradient,
      glassGradient: glassGradient ?? this.glassGradient,
      cardShadow: cardShadow ?? this.cardShadow,
      elevatedShadow: elevatedShadow ?? this.elevatedShadow,
      glassBlurSigma: glassBlurSigma ?? this.glassBlurSigma,
      defaultCardStyle: defaultCardStyle ?? this.defaultCardStyle,
      spacing: spacing ?? this.spacing,
      radius: radius ?? this.radius,
      motion: motion ?? this.motion,
      typography: typography ?? this.typography,
    );
  }

  @override
  AtenoTokens lerp(covariant ThemeExtension<AtenoTokens>? other, double t) {
    if (other is! AtenoTokens) return this;
    final snap = t < 0.5 ? this : other;
    return AtenoTokens(
      mode: snap.mode,
      primary: Color.lerp(primary, other.primary, t) ?? primary,
      primaryLight:
          Color.lerp(primaryLight, other.primaryLight, t) ?? primaryLight,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t) ?? onPrimary,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      success: Color.lerp(success, other.success, t) ?? success,
      successSoft: Color.lerp(successSoft, other.successSoft, t) ?? successSoft,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      warningSoft: Color.lerp(warningSoft, other.warningSoft, t) ?? warningSoft,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
      dangerSoft: Color.lerp(dangerSoft, other.dangerSoft, t) ?? dangerSoft,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t) ?? surfaceCard,
      surfaceElevated:
          Color.lerp(surfaceElevated, other.surfaceElevated, t) ??
          surfaceElevated,
      surfaceTonal:
          Color.lerp(surfaceTonal, other.surfaceTonal, t) ?? surfaceTonal,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t) ?? textPrimary,
      textSecondary:
          Color.lerp(textSecondary, other.textSecondary, t) ?? textSecondary,
      textMuted: Color.lerp(textMuted, other.textMuted, t) ?? textMuted,
      border: Color.lerp(border, other.border, t) ?? border,
      borderSubtle:
          Color.lerp(borderSubtle, other.borderSubtle, t) ?? borderSubtle,
      glassBackground:
          Color.lerp(glassBackground, other.glassBackground, t) ??
          glassBackground,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t) ?? glassBorder,
      scrim: Color.lerp(scrim, other.scrim, t) ?? scrim,
      primaryGradient:
          LinearGradient.lerp(primaryGradient, other.primaryGradient, t) ??
          primaryGradient,
      cardGradient:
          LinearGradient.lerp(cardGradient, other.cardGradient, t) ??
          cardGradient,
      glassGradient:
          LinearGradient.lerp(glassGradient, other.glassGradient, t) ??
          glassGradient,
      cardShadow:
          BoxShadow.lerpList(cardShadow, other.cardShadow, t) ?? cardShadow,
      elevatedShadow:
          BoxShadow.lerpList(elevatedShadow, other.elevatedShadow, t) ??
          elevatedShadow,
      glassBlurSigma:
          lerpDouble(glassBlurSigma, other.glassBlurSigma, t) ?? glassBlurSigma,
      defaultCardStyle: snap.defaultCardStyle,
      spacing: spacing.lerp(other.spacing, t),
      radius: radius.lerp(other.radius, t),
      motion: snap.motion,
      typography: snap.typography,
    );
  }
}
