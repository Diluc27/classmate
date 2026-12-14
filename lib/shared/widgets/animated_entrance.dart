import 'package:flutter/material.dart';

import '../theme/ateno_tokens.dart';
import '../theme/theme_settings.dart';

/// Subtle entrance animation: fades in and slides up slightly.
/// Plays once when first inserted into the widget tree, respecting both
/// system reduce-motion and the in-app Motion setting.
/// Rebuild-safe: pass a stable `key` (e.g. `ValueKey(item.id)`) to prevent
/// replay on parent rebuilds.
class EntranceFadeSlide extends StatelessWidget {
  final Widget child;
  final int index;
  final double slideDistance;

  const EntranceFadeSlide({
    super.key,
    required this.child,
    this.index = 0,
    this.slideDistance = 12.0,
  });

  @override
  Widget build(BuildContext context) {
    final effective = AtenoMotionTokens.resolveEffective(context);
    if (effective == MotionPreference.off) {
      return child;
    }

    final tokens = AtenoTokens.of(context);
    final cappedIndex = index.clamp(0, 6);
    final isReduced = effective == MotionPreference.reduced;
    final duration = isReduced
        ? tokens.motion.fast
        : Duration(
            milliseconds:
                tokens.motion.medium.inMilliseconds + (cappedIndex * 40),
          );
    final distance = isReduced ? 0.0 : slideDistance;
    final curve = tokens.motion.resolveCurve(
      context,
      tokens.motion.emphasizedDecelerate,
    );

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: duration,
      curve: curve,
      builder: (context, value, child) {
        return Opacity(
          opacity: value.clamp(0.0, 1.0),
          child: distance == 0.0
              ? child
              : Transform.translate(
                  offset: Offset(0, distance * (1.0 - value)),
                  child: child,
                ),
        );
      },
      child: child,
    );
  }
}
