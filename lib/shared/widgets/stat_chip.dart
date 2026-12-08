// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/ateno_tokens.dart';

enum StatChipTone { neutral, primary, success, warning, danger }

/// Compact pill badge for metrics and statuses with tabular numeric support.
class StatChip extends StatelessWidget {
  final String label;
  final String? value;
  final IconData? icon;
  final StatChipTone tone;
  final Color? color;
  final bool compact;

  const StatChip({
    super.key,
    required this.label,
    this.value,
    this.icon,
    this.tone = StatChipTone.neutral,
    this.color,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AtenoTokens.of(context);

    final (fg, bg) = color != null
        ? (color!, color!.withValues(alpha: 0.14))
        : switch (tone) {
            StatChipTone.neutral => (
              tokens.textSecondary,
              tokens.surfaceElevated,
            ),
            StatChipTone.primary => (
              tokens.primary,
              tokens.primary.withValues(alpha: 0.12),
            ),
            StatChipTone.success => (tokens.success, tokens.successSoft),
            StatChipTone.warning => (tokens.warning, tokens.warningSoft),
            StatChipTone.danger => (tokens.danger, tokens.dangerSoft),
          };

    final horizontal = compact ? tokens.spacing.xs : tokens.spacing.sm;
    final vertical = compact ? 4.0 : 6.0;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(tokens.radius.sm),
        border: Border.all(color: fg.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 13 : 15, color: fg),
            SizedBox(width: tokens.spacing.xxs),
          ],
          if (value != null) ...[
            Text(
              value!,
              style: tokens.typography.statSmall.copyWith(
                color: fg,
                fontSize: compact ? 12 : 13,
              ),
            ),
            SizedBox(width: tokens.spacing.xxs),
          ],
          Text(
            label,
            style: tokens.typography.labelLarge.copyWith(
              color: fg,
              fontSize: compact ? 11.5 : 12.5,
            ),
          ),
        ],
      ),
    );
  }
}
