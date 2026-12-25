import 'package:flutter/material.dart';

import '../theme/ateno_tokens.dart';
import '../theme/theme_settings.dart';

/// Page transition respecting [AtenoTokens] motion tokens and system
/// reduce-motion settings.
class PremiumPageRoute<T> extends PageRouteBuilder<T> {
  final Widget page;

  PremiumPageRoute({required this.page})
    : super(
        pageBuilder: (context, animation, secondaryAnimation) => page,
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 250),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final effective = AtenoMotionTokens.resolveEffective(context);
          if (effective == MotionPreference.off) {
            return child;
          }

          final tokens = AtenoTokens.of(context);
          final curvedAnimation = CurvedAnimation(
            parent: animation,
            curve: tokens.motion.resolveCurve(
              context,
              tokens.motion.emphasizedDecelerate,
            ),
            reverseCurve: tokens.motion.emphasizedAccelerate,
          );

          if (effective == MotionPreference.reduced) {
            return FadeTransition(opacity: curvedAnimation, child: child);
          }

          return FadeTransition(
            opacity: curvedAnimation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.0, 0.03),
                end: Offset.zero,
              ).animate(curvedAnimation),
              child: child,
            ),
          );
        },
      );
}
