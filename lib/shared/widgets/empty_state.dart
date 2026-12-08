import 'package:flutter/material.dart';

import '../theme/ateno_tokens.dart';
import 'animated_entrance.dart';

/// EmptyState v2 built on [AtenoTokens] with soft tonal depth and motion-safe
/// entrance.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AtenoTokens.of(context);
    final badgeSize = compact ? 64.0 : 84.0;
    final iconSize = compact ? 28.0 : 36.0;

    return EntranceFadeSlide(
      slideDistance: compact ? 10 : 18,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(compact ? tokens.spacing.lg : tokens.spacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: badgeSize,
                height: badgeSize,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      tokens.primary.withValues(alpha: 0.14),
                      tokens.accent.withValues(alpha: 0.07),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(
                    compact ? tokens.radius.md : tokens.radius.xl,
                  ),
                  border: Border.all(
                    color: tokens.primary.withValues(alpha: 0.14),
                  ),
                ),
                child: Icon(
                  icon,
                  size: iconSize,
                  color: tokens.primary.withValues(alpha: 0.78),
                ),
              ),
              SizedBox(height: compact ? tokens.spacing.sm : tokens.spacing.lg),
              Text(
                title,
                style: tokens.typography.titleMedium.copyWith(
                  fontSize: compact ? 16 : 18,
                  color: tokens.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              if (subtitle != null) ...[
                SizedBox(height: tokens.spacing.xs),
                Text(
                  subtitle!,
                  style: tokens.typography.bodyMedium.copyWith(
                    color: tokens.textMuted,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                SizedBox(height: tokens.spacing.xl),
                ElevatedButton(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
