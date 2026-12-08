import 'dart:ui' show ImageFilter;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/ateno_tokens.dart';
import '../theme/theme_settings.dart';
import 'press_scale.dart';

/// Surface card supporting flat, tonal, and glass visual treatments driven by
/// [AtenoTokens].
class AtenoCard extends StatelessWidget {
  final Widget child;
  final AtenoCardStyle? style;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? borderRadius;
  final Color? accentColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;

  const AtenoCard({
    super.key,
    required this.child,
    this.style,
    this.padding,
    this.margin,
    this.borderRadius,
    this.accentColor,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AtenoTokens.of(context);
    final resolvedStyle = style ?? tokens.defaultCardStyle;
    final radius = borderRadius ?? tokens.radius.md;
    final resolvedPadding = padding ?? EdgeInsets.all(tokens.spacing.cardPadding);
    final borderRadiusGeometry = BorderRadius.circular(radius);

    Widget surface = switch (resolvedStyle) {
      AtenoCardStyle.flat => Container(
        padding: resolvedPadding,
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: borderRadiusGeometry,
          border: Border.all(
            color: accentColor?.withValues(alpha: 0.35) ?? tokens.border,
          ),
        ),
        child: child,
      ),
      AtenoCardStyle.tonal => Container(
        padding: resolvedPadding,
        decoration: BoxDecoration(
          color: accentColor != null
              ? Color.alphaBlend(
                  accentColor!.withValues(alpha: 0.08),
                  tokens.surfaceCard,
                )
              : null,
          gradient: accentColor == null ? tokens.cardGradient : null,
          borderRadius: borderRadiusGeometry,
          border: Border.all(
            color: accentColor?.withValues(alpha: 0.25) ?? tokens.borderSubtle,
          ),
          boxShadow: tokens.cardShadow,
        ),
        child: child,
      ),
      AtenoCardStyle.glass => ClipRRect(
        borderRadius: borderRadiusGeometry,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: tokens.glassBlurSigma,
            sigmaY: tokens.glassBlurSigma,
          ),
          child: Container(
            padding: resolvedPadding,
            decoration: BoxDecoration(
              gradient: tokens.glassGradient,
              borderRadius: borderRadiusGeometry,
              border: Border.all(
                color:
                    accentColor?.withValues(alpha: 0.35) ?? tokens.glassBorder,
              ),
              boxShadow: tokens.cardShadow,
            ),
            child: child,
          ),
        ),
      ),
    };

    if (onTap != null || onLongPress != null) {
      surface = PressScale(
        onTap: onTap,
        onLongPress: onLongPress,
        semanticLabel: semanticLabel,
        child: surface,
      );
    } else if (semanticLabel != null) {
      surface = Semantics(label: semanticLabel, child: surface);
    }

    if (margin != null) {
      return Padding(padding: margin!, child: surface);
    }
    return surface;
  }
}
